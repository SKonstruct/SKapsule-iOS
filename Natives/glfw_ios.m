#define GLES_SILENCE_DEPRECATION 1
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>   // GL_DEPTH24_STENCIL8_OES
#import <UIKit/UIKit.h>
#import "NativeBridge.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include "jni.h"

extern EAGLContext *gEAGLContext;
extern CAEAGLLayer *gEAGLLayer;
extern GLuint gRenderbuffer;
extern GLuint gFramebuffer;
#include "skgfx.h"
extern GLuint gDepthRenderbuffer;

// Input is produced on UIKit/GameController threads and drained on SK's main
// loop thread by GLFW.java. Keep the wire format in sync with GLFW.java.
#define EV_CURSOR_POS 1
#define EV_MOUSE_BUTTON 2
#define EV_SCROLL 3
#define EV_KEY 4
#define EV_CHAR 5
#define EV_FRAMEBUFFER_SIZE 6

#define INPUT_Q_CAP 2048
static struct {
    pthread_mutex_t lock;
    int32_t records[INPUT_Q_CAP][4];
    int head;
    int tail;
} inputQueue = { .lock = PTHREAD_MUTEX_INITIALIZER };

static void input_push(int32_t type, int32_t a, int32_t b, int32_t c) {
    pthread_mutex_lock(&inputQueue.lock);
    int next = (inputQueue.tail + 1) % INPUT_Q_CAP;
    if (next != inputQueue.head) {
        int32_t *record = inputQueue.records[inputQueue.tail];
        record[0] = type;
        record[1] = a;
        record[2] = b;
        record[3] = c;
        inputQueue.tail = next;
    }
    pthread_mutex_unlock(&inputQueue.lock);
}

#define GP_BUTTONS 15
#define GP_AXES 6
#define GP_AXIS_LTRIGGER 4
#define GP_AXIS_RTRIGGER 5
static struct {
    pthread_mutex_t lock;
    atomic_bool physicalActive;
    atomic_bool virtualActive;
    int8_t buttons[GP_BUTTONS];
    float axes[GP_AXES];
} gamepad = { .lock = PTHREAD_MUTEX_INITIALIZER };

static BOOL gamepad_active(void) {
    return atomic_load(&gamepad.physicalActive) || atomic_load(&gamepad.virtualActive);
}

static void gamepad_reset(void) {
    pthread_mutex_lock(&gamepad.lock);
    memset(gamepad.buttons, 0, sizeof(gamepad.buttons));
    memset(gamepad.axes, 0, sizeof(gamepad.axes));
    gamepad.axes[GP_AXIS_LTRIGGER] = -1.0f;
    gamepad.axes[GP_AXIS_RTRIGGER] = -1.0f;
    pthread_mutex_unlock(&gamepad.lock);
}

void sk_input_push_cursor(int x, int y) {
    input_push(EV_CURSOR_POS, x, y, 0);
}

/// One notch of the wheel; positive is up. SK reads discrete ticks, not pixels.
void sk_input_push_scroll(int ticks) {
    if (ticks != 0) input_push(EV_SCROLL, ticks, 0, 0);
}

void sk_input_push_mouse_button(int button, BOOL pressed) {
    input_push(EV_MOUSE_BUTTON, button, pressed ? 1 : 0, 0);
}

void sk_input_push_key(int key, int action, int modifiers) {
    input_push(EV_KEY, key, action, modifiers);
}

void sk_input_push_char(int codepoint) {
    input_push(EV_CHAR, codepoint, 0, 0);
}

void sk_input_push_framebuffer_size(int width, int height) {
    input_push(EV_FRAMEBUFFER_SIZE, width, height, 0);
}

void sk_gamepad_set_virtual_active(BOOL active) {
    BOOL wasActive = gamepad_active();
    atomic_store(&gamepad.virtualActive, active);
    if ((active && !wasActive) || !gamepad_active()) {
        gamepad_reset();
    }
}

void sk_gamepad_set_physical_active(BOOL active) {
    BOOL wasActive = gamepad_active();
    atomic_store(&gamepad.physicalActive, active);
    if ((active && !wasActive) || !gamepad_active()) {
        gamepad_reset();
    }
}

void sk_gamepad_set_button(int index, BOOL pressed) {
    if (index < 0 || index >= GP_BUTTONS) return;
    pthread_mutex_lock(&gamepad.lock);
    gamepad.buttons[index] = pressed ? 1 : 0;
    pthread_mutex_unlock(&gamepad.lock);
}

void sk_gamepad_set_axis(int index, float value) {
    if (index < 0 || index >= GP_AXES) return;
    pthread_mutex_lock(&gamepad.lock);
    gamepad.axes[index] = value;
    pthread_mutex_unlock(&gamepad.lock);
}

static jint nativeDrainInput(JNIEnv *env, jclass clazz, jintArray out) {
    if (!out) return 0;

    jsize capacity = (*env)->GetArrayLength(env, out) / 4;
    if (capacity <= 0) return 0;

    jint tempBuf[1024];
    jsize limit = (capacity < 256) ? capacity : 256;

    int count = 0;
    pthread_mutex_lock(&inputQueue.lock);
    while (count < limit && inputQueue.head != inputQueue.tail) {
        int32_t *record = inputQueue.records[inputQueue.head];
        tempBuf[count * 4] = record[0];
        tempBuf[count * 4 + 1] = record[1];
        tempBuf[count * 4 + 2] = record[2];
        tempBuf[count * 4 + 3] = record[3];
        inputQueue.head = (inputQueue.head + 1) % INPUT_Q_CAP;
        count++;
    }
    pthread_mutex_unlock(&inputQueue.lock);

    if (count > 0) {
        (*env)->SetIntArrayRegion(env, out, 0, count * 4, tempBuf);
    }
    return count;
}

// The drawable size, published by GameViewController whenever it (re)builds the drawable.
// This must never be answered by asking GL: the only caller is glfwCreateWindow, which
// LWJGL runs *before* glfwMakeContextCurrent, so there is no current context and every
// glGet is a silent no-op. That is what made the game start with a full-size viewport in a
// render-scaled framebuffer, showing only the bottom-left corner. Android has always read
// plain cached ints here (sklauncher.c's gfx.width/height); this matches it.
static atomic_int gDrawableWidth;
static atomic_int gDrawableHeight;

void sk_gl_set_drawable_size(int width, int height) {
    if (width <= 0 || height <= 0) return;
    atomic_store(&gDrawableWidth, width);
    atomic_store(&gDrawableHeight, height);
}

// The graphics pass (skgfx.c). What the game was last told its window size is, packed w<<32|h, 0 until
// it first asks; the native drawable size as the view controller last said it (it changes a moment
// after the settings do).
static _Atomic uint64_t gToldSize;
static atomic_int gNativeWidth;
static atomic_int gNativeHeight;

static void believed_size(int *w, int *h) {
    int dw = atomic_load(&gDrawableWidth);
    int dh = atomic_load(&gDrawableHeight);
    if (skgfx_wanted() && atomic_load(&gNativeWidth) > 0 && atomic_load(&gNativeHeight) > 0) {
        dw = atomic_load(&gNativeWidth);
        dh = atomic_load(&gNativeHeight);
    }
    skgfx_believed_size(dw, dh, w, h);
}

// The game only learns its size when it asks (nativeGetSurfaceSize) or is told. A later change, from the
// resolution slider or the graphics settings, is told as a framebuffer-size event.
static void push_size_if_changed(void) {
    uint64_t old = atomic_load(&gToldSize);
    if (old == 0) return;
    int w, h;
    believed_size(&w, &h);
    uint64_t now = ((uint64_t)(uint32_t)w << 32) | (uint32_t)h;
    if (now != old && atomic_compare_exchange_strong(&gToldSize, &old, now)) {
        input_push(EV_FRAMEBUFFER_SIZE, w, h, 0);
    }
}

// The shader effects of the graphics pass: on or off. Set before sk_gl_set_gfx_config, which pushes the game's size.
void sk_gl_set_gfx_fx(int on) {
    skgfx_set_fx(on);
}

void sk_gl_set_gfx_config(int enabled, float scale, float sharpen, int hud, int nativeWidth, int nativeHeight) {
    atomic_store(&gNativeWidth, nativeWidth);
    atomic_store(&gNativeHeight, nativeHeight);
    skgfx_set_config(enabled, scale, sharpen, hud);
    push_size_if_changed();
}

uint64_t sk_gfx_frame_count(void) {
    return skgfx_frames();
}

static jintArray nativeGetSurfaceSize(JNIEnv *env, jclass clazz) {
    jintArray result = (*env)->NewIntArray(env, 2);
    if (result != NULL) {
        jint dims[2];
        int width = atomic_load(&gDrawableWidth);
        int height = atomic_load(&gDrawableHeight);
        if (width > 0 && height > 0) {
            int believedW, believedH;
            believed_size(&believedW, &believedH);
            atomic_store(&gToldSize, ((uint64_t)(uint32_t)believedW << 32) | (uint32_t)believedH);
            dims[0] = (jint)believedW;
            dims[1] = (jint)believedH;
        } else {
            // Nothing has built a drawable yet. Use the layer's own scale rather than the
            // screen's, so the render-scale divisor is still honoured.
            CGSize size = UIScreen.mainScreen.bounds.size;
            CGFloat scale = gEAGLLayer ? gEAGLLayer.contentsScale : UIScreen.mainScreen.scale;
            dims[0] = (jint)(size.width * scale);
            dims[1] = (jint)(size.height * scale);
        }
        (*env)->SetIntArrayRegion(env, result, 0, 2, dims);
    }
    return result;
}

#include <dlfcn.h>

static void gl4es_bring_up_once(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *gl4esPath = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/libgl4es.dylib"];
        void *gl4es = dlopen(gl4esPath.UTF8String, RTLD_NOW | RTLD_GLOBAL);
        if (!gl4es) {
            NSLog(@"[glfw] dlopen libgl4es.dylib failed: %s", dlerror());
            return;
        }

        void (*init_gl4es)(void) = dlsym(gl4es, "initialize_gl4es");
        if (init_gl4es) {
            init_gl4es();
            NSLog(@"[glfw] gl4es initialized!");
            // The graphics pass hooks into gl4es now, and starts drawing offscreen before the first
            // frame if the settings ask for it.
            skgfx_init(gl4es);
            int drawableW = atomic_load(&gDrawableWidth);
            int drawableH = atomic_load(&gDrawableHeight);
            if (drawableW > 0 && drawableH > 0) skgfx_after_swap(gFramebuffer, drawableW, drawableH);
        } else {
            NSLog(@"[glfw] dlsym initialize_gl4es failed: %s", dlerror());
        }
    });
}

// Set once the game's render thread first takes gEAGLContext. Until then the main thread may still
// rebuild the renderbuffer (the portrait sign-in phase ends with a rotation before that).
static atomic_int gContextTaken;

int sk_gl_context_taken(void) {
    return atomic_load(&gContextTaken);
}

static void nativeMakeContextCurrent(JNIEnv *env, jclass clazz, jlong window) {
    atomic_store(&gContextTaken, 1);
    [EAGLContext setCurrentContext:gEAGLContext];

    // Dynamically call native GLES glBindFramebuffer to bind the custom FBO on the render thread context.
    // We must do this dynamically using dlsym to bypass gl4es interception before it is initialized.
    if (gFramebuffer != 0) {
        static void (*native_glBindFramebuffer)(GLenum, GLuint) = NULL;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
          void *gles = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_NOW);
          if (gles) {
              native_glBindFramebuffer = dlsym(gles, "glBindFramebuffer");
          }
        });
        if (native_glBindFramebuffer) {
            native_glBindFramebuffer(GL_FRAMEBUFFER, gFramebuffer);
        }
    }

    gl4es_bring_up_once();
}

static BOOL gRenderReadyFired = NO;

// Cleared when a new game surface is built: otherwise a second launch in the same process
// never fires onRenderReady and the boot overlay stays up forever.
void sk_gl_reset_render_ready(void) {
    gRenderReadyFired = NO;
    atomic_store(&gContextTaken, 0);
}

// Rebuilding the drawable is GL work, and this context belongs to SK's render thread --
// doing it from the main thread is undefined behaviour that corrupts the driver's heap.
// The resolution slider therefore only raises this flag; the resize happens below, at the
// end of a frame, on the thread that owns the context.
static atomic_int gResizePending;

void sk_gl_request_resize(void) {
    atomic_store_explicit(&gResizePending, 1, memory_order_release);
}

static void apply_pending_resize(void) {
    glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
    [gEAGLContext renderbufferStorage:GL_RENDERBUFFER fromDrawable:gEAGLLayer];

    GLint width = 0, height = 0;
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &width);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &height);

    if (gDepthRenderbuffer) {
        glBindFramebuffer(GL_FRAMEBUFFER, gFramebuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, gDepthRenderbuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, width, height);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
    }

    // Tell SK the framebuffer changed so it re-lays out its HUD and render targets. The
    // callback runs on this same thread when GLFW.java drains the queue, so it is safe to
    // let it rebuild GL objects. Only ever pushed for a deliberate resolution change.
    if (width > 0 && height > 0) {
        sk_gl_set_drawable_size((int)width, (int)height);
        push_size_if_changed();
    }
}

// iOS kills an app that submits GL work once it is in the background, and the render thread
// only ever reaches the GPU through nativeSwapBuffers' present. SceneDelegate raises this when
// the scene stops being active and clears it when it is active again.
static struct {
    pthread_mutex_t lock;
    pthread_cond_t resumed;
    BOOL paused;
} glPause = { .lock = PTHREAD_MUTEX_INITIALIZER, .resumed = PTHREAD_COND_INITIALIZER };

void sk_gl_set_paused(BOOL paused) {
    pthread_mutex_lock(&glPause.lock);
    glPause.paused = paused;
    if (!paused) pthread_cond_broadcast(&glPause.resumed);
    pthread_mutex_unlock(&glPause.lock);
}

/// Called at the end of a frame, on the thread that owns the context. Parks it until the app
/// is active again, so the game neither submits GL nor spins in the background.
static void wait_until_active(void) {
    pthread_mutex_lock(&glPause.lock);
    BOOL paused = glPause.paused;
    pthread_mutex_unlock(&glPause.lock);
    if (!paused) return;

    // Still allowed here (the scene is only resigning); finish what was queued so nothing
    // is left in flight when the app is suspended.
    [EAGLContext setCurrentContext:gEAGLContext];
    glFinish();

    pthread_mutex_lock(&glPause.lock);
    while (glPause.paused) pthread_cond_wait(&glPause.resumed, &glPause.lock);
    pthread_mutex_unlock(&glPause.lock);
}

static void nativeSwapBuffers(JNIEnv *env, jclass clazz, jlong window) {
    wait_until_active();
    [EAGLContext setCurrentContext:gEAGLContext];
    // The graphics pass composes the offscreen scene onto the window's framebuffer first.
    int drawableW = atomic_load(&gDrawableWidth);
    int drawableH = atomic_load(&gDrawableHeight);
    if (drawableW > 0 && drawableH > 0) skgfx_present(gFramebuffer, drawableW, drawableH);
    glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
    [gEAGLContext presentRenderbuffer:GL_RENDERBUFFER];

    // After the present, so the frame just shown was rendered at the old size.
    if (atomic_exchange_explicit(&gResizePending, 0, memory_order_acquire))
        apply_pending_resize();
    drawableW = atomic_load(&gDrawableWidth);
    drawableH = atomic_load(&gDrawableHeight);
    if (drawableW > 0 && drawableH > 0) skgfx_after_swap(gFramebuffer, drawableW, drawableH);
    push_size_if_changed();

    if (!gRenderReadyFired) {
        gRenderReadyFired = YES;
        [SKNativeBridge onRenderReady];
    }
}

static jboolean nativeGamepadPresent(JNIEnv *env, jclass clazz) {
    return gamepad_active() ? JNI_TRUE : JNI_FALSE;
}

static jboolean nativeGetGamepadState(JNIEnv *env, jclass clazz, jbyteArray outButtons, jfloatArray outAxes) {
    if (!gamepad_active() || !outButtons || !outAxes ||
        (*env)->GetArrayLength(env, outButtons) < GP_BUTTONS ||
        (*env)->GetArrayLength(env, outAxes) < GP_AXES) {
        return JNI_FALSE;
    }

    int8_t buttons[GP_BUTTONS];
    float axes[GP_AXES];
    pthread_mutex_lock(&gamepad.lock);
    memcpy(buttons, gamepad.buttons, sizeof(buttons));
    memcpy(axes, gamepad.axes, sizeof(axes));
    pthread_mutex_unlock(&gamepad.lock);

    (*env)->SetByteArrayRegion(env, outButtons, 0, GP_BUTTONS, (const jbyte *)buttons);
    (*env)->SetFloatArrayRegion(env, outAxes, 0, GP_AXES, axes);
    return JNI_TRUE;
}

// The game's own mouse cursor: the art it selected as its window cursor (GLFW.glfwSetCursor in the shim), RGBA with
// a hotspot, in game pixels. The game screen draws it where the game's cursor is when the setting is on. No pixels
// (width 0) means there is no cursor to draw. Posted on the main queue; userInfo has `image` (a UIImage, 1 pixel per
// point of art) and `hotspot` (an NSValue CGPoint in the same pixels) when there is art.
NSString *const SKGameCursorDidChangeNotification = @"SKGameCursorDidChange";

static void SKFreeCursorPixels(void *info, const void *data, size_t size) {
    free((void *)data);
}

static void nativeSetCursor(JNIEnv *env, jclass clazz, jint w, jint h, jbyteArray rgba, jint hx, jint hy) {
    UIImage *image = nil;
    if (w > 0 && h > 0 && rgba != NULL && (jlong)w * h <= 128 * 128 && (*env)->GetArrayLength(env, rgba) == w * h * 4) {
        size_t n = (size_t)w * h * 4;
        uint8_t *px = malloc(n);
        if (px) {
            (*env)->GetByteArrayRegion(env, rgba, 0, (jsize)n, (jbyte *)px);
            // The game's pixels are straight RGBA; CoreGraphics wants them premultiplied.
            for (size_t i = 0; i < n; i += 4) {
                uint32_t a = px[i + 3];
                px[i] = (uint8_t)((px[i] * a + 127) / 255);
                px[i + 1] = (uint8_t)((px[i + 1] * a + 127) / 255);
                px[i + 2] = (uint8_t)((px[i + 2] * a + 127) / 255);
            }
            CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, px, n, SKFreeCursorPixels);
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGImageRef cg = provider ? CGImageCreate(w, h, 8, 32, (size_t)w * 4, space,
                                                     kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast, provider,
                                                     NULL, false, kCGRenderingIntentDefault)
                                     : NULL;
            if (cg) {
                image = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
                CGImageRelease(cg);
            }
            if (provider) CGDataProviderRelease(provider);  // frees the pixels once the image is gone
            else free(px);
            CGColorSpaceRelease(space);
        }
    }
    NSDictionary *info = image ? @{@"image" : image, @"hotspot" : [NSValue valueWithCGPoint:CGPointMake(hx, hy)]} : @{};
    dispatch_async(dispatch_get_main_queue(), ^{
      [NSNotificationCenter.defaultCenter postNotificationName:SKGameCursorDidChangeNotification object:nil userInfo:info];
    });
}

void register_glfw_natives(JNIEnv *env, jclass glfwClass) {
    JNINativeMethod methods[] = {{"nativeDrainInput", "([I)I", (void *)&nativeDrainInput},
                                 {"nativeGetSurfaceSize", "()[I", (void *)&nativeGetSurfaceSize},
                                 {"nativeMakeContextCurrent", "(J)V", (void *)&nativeMakeContextCurrent},
                                 {"nativeSwapBuffers", "(J)V", (void *)&nativeSwapBuffers},
                                 {"nativeGamepadPresent", "()Z", (void *)&nativeGamepadPresent},
                                 {"nativeGetGamepadState", "([B[F)Z", (void *)&nativeGetGamepadState},
                                 {"nativeSetCursor", "(II[BII)V", (void *)&nativeSetCursor}};

    (*env)->RegisterNatives(env, glfwClass, methods, sizeof(methods) / sizeof(methods[0]));
}
