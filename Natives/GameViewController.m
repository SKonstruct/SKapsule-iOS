#define GLES_SILENCE_DEPRECATION 1
#import "GameViewController.h"
#import "SKEditorsPack.h"
#import "JavaLauncher.h"
#import "NativeBridge.h"
#import "SKBrandLogo.h"
#import "SKEventMusic.h"
#import "SKEventTheme.h"
#import "SKBuiltinJIT.h"
#import "SKInstaller.h"
#import "SKKeyboardBridge.h"
#import "SKLayoutLibrary.h"
#import "SKMouseButtons.h"
#import "SKReporter.h"
#import "SKTouchControlOverlay.h"
#import "utils.h"

#import <GameController/GameController.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach.h>
#include <math.h>
#include <os/proc.h>

extern void sk_input_push_cursor(int x, int y);
extern void sk_input_push_framebuffer_size(int width, int height);
extern void sk_gl_request_resize(void);
extern NSString *const SKGameCursorDidChangeNotification;  // glfw_ios.m
extern NSString *const SKAwtFrameDidChangeNotification;    // glfw_ios.m
extern int sk_gl_context_taken(void);
extern void sk_gl_lock_handover(void);
extern void sk_gl_unlock_handover(void);
extern void sk_gl_set_drawable_size(int width, int height);
extern void sk_gl_set_gfx_fx(int on);
extern void sk_gl_set_gfx_fx_quality(int quality);
extern void sk_gl_set_gfx_config(int enabled, float scale, float sharpen, int hud, int nativeWidth, int nativeHeight);
extern uint64_t sk_gfx_frame_count(void);
#import "SKGfxSettings.h"
extern void sk_gl_reset_render_ready(void);
extern void sk_input_push_mouse_button(int button, BOOL pressed);
extern void sk_input_push_scroll(int ticks);
extern void sk_input_push_key(int key, int action, int modifiers);
extern void sk_input_push_char(int codepoint);
extern void sk_gamepad_set_virtual_active(BOOL active);
extern void sk_gamepad_set_physical_active(BOOL active);
extern void sk_gamepad_set_button(int index, BOOL pressed);
extern void sk_gamepad_set_axis(int index, float value);

enum {
    SKGamepadButtonA,
    SKGamepadButtonB,
    SKGamepadButtonX,
    SKGamepadButtonY,
    SKGamepadButtonLeftBumper,
    SKGamepadButtonRightBumper,
    SKGamepadButtonBack,
    SKGamepadButtonStart,
    SKGamepadButtonGuide,
    SKGamepadButtonLeftThumb,
    SKGamepadButtonRightThumb,
    SKGamepadButtonDpadUp,
    SKGamepadButtonDpadRight,
    SKGamepadButtonDpadDown,
    SKGamepadButtonDpadLeft,
};

enum {
    SKGamepadAxisLeftX,
    SKGamepadAxisLeftY,
    SKGamepadAxisRightX,
    SKGamepadAxisRightY,
    SKGamepadAxisLeftTrigger,
    SKGamepadAxisRightTrigger,
};

static const CGFloat SKAxisDeadzone = 0.15;

EAGLContext *gEAGLContext = nil;
CAEAGLLayer *gEAGLLayer = nil;
GLuint gRenderbuffer = 0;
GLuint gFramebuffer = 0;
GLuint gDepthRenderbuffer = 0;

static int glfw_key_code(UIKeyboardHIDUsage usage) {
    if (usage >= UIKeyboardHIDUsageKeyboardA && usage <= UIKeyboardHIDUsageKeyboardZ) {
        return 'A' + (int)(usage - UIKeyboardHIDUsageKeyboardA);
    }
    if (usage >= UIKeyboardHIDUsageKeyboard1 && usage <= UIKeyboardHIDUsageKeyboard9) {
        return '1' + (int)(usage - UIKeyboardHIDUsageKeyboard1);
    }
    if (usage >= UIKeyboardHIDUsageKeyboardF1 && usage <= UIKeyboardHIDUsageKeyboardF12) {
        return 290 + (int)(usage - UIKeyboardHIDUsageKeyboardF1);
    }
    if (usage >= UIKeyboardHIDUsageKeypad1 && usage <= UIKeyboardHIDUsageKeypad9) {
        return 321 + (int)(usage - UIKeyboardHIDUsageKeypad1);
    }

    switch (usage) {
        case UIKeyboardHIDUsageKeyboard0:
            return '0';
        case UIKeyboardHIDUsageKeyboardSpacebar:
            return 32;
        case UIKeyboardHIDUsageKeyboardQuote:
            return 39;
        case UIKeyboardHIDUsageKeyboardComma:
            return 44;
        case UIKeyboardHIDUsageKeyboardHyphen:
            return 45;
        case UIKeyboardHIDUsageKeyboardPeriod:
            return 46;
        case UIKeyboardHIDUsageKeyboardSlash:
            return 47;
        case UIKeyboardHIDUsageKeyboardSemicolon:
            return 59;
        case UIKeyboardHIDUsageKeyboardEqualSign:
            return 61;
        case UIKeyboardHIDUsageKeyboardOpenBracket:
            return 91;
        case UIKeyboardHIDUsageKeyboardBackslash:
            return 92;
        case UIKeyboardHIDUsageKeyboardCloseBracket:
            return 93;
        case UIKeyboardHIDUsageKeyboardGraveAccentAndTilde:
            return 96;
        case UIKeyboardHIDUsageKeyboardEscape:
            return 256;
        case UIKeyboardHIDUsageKeyboardReturnOrEnter:
            return 257;
        case UIKeyboardHIDUsageKeypadEnter:
            return 257;
        case UIKeyboardHIDUsageKeyboardTab:
            return 258;
        case UIKeyboardHIDUsageKeyboardDeleteOrBackspace:
            return 259;
        case UIKeyboardHIDUsageKeyboardInsert:
            return 260;
        case UIKeyboardHIDUsageKeyboardDeleteForward:
            return 261;
        case UIKeyboardHIDUsageKeyboardRightArrow:
            return 262;
        case UIKeyboardHIDUsageKeyboardLeftArrow:
            return 263;
        case UIKeyboardHIDUsageKeyboardDownArrow:
            return 264;
        case UIKeyboardHIDUsageKeyboardUpArrow:
            return 265;
        case UIKeyboardHIDUsageKeyboardPageUp:
            return 266;
        case UIKeyboardHIDUsageKeyboardPageDown:
            return 267;
        case UIKeyboardHIDUsageKeyboardHome:
            return 268;
        case UIKeyboardHIDUsageKeyboardEnd:
            return 269;
        case UIKeyboardHIDUsageKeyboardCapsLock:
            return 280;
        case UIKeyboardHIDUsageKeyboardScrollLock:
            return 281;
        case UIKeyboardHIDUsageKeypadNumLock:
            return 282;
        case UIKeyboardHIDUsageKeyboardPrintScreen:
            return 283;
        case UIKeyboardHIDUsageKeyboardPause:
            return 284;
        case UIKeyboardHIDUsageKeypadPeriod:
            return 330;
        case UIKeyboardHIDUsageKeypadSlash:
            return 331;
        case UIKeyboardHIDUsageKeypadAsterisk:
            return 332;
        case UIKeyboardHIDUsageKeypadHyphen:
            return 333;
        case UIKeyboardHIDUsageKeypadPlus:
            return 334;
        case UIKeyboardHIDUsageKeypad0:
            return 320;
        case UIKeyboardHIDUsageKeypadEqualSign:
            return 336;
        case UIKeyboardHIDUsageKeyboardLeftShift:
            return 340;
        case UIKeyboardHIDUsageKeyboardLeftControl:
            return 341;
        case UIKeyboardHIDUsageKeyboardLeftAlt:
            return 342;
        case UIKeyboardHIDUsageKeyboardLeftGUI:
            return 343;
        case UIKeyboardHIDUsageKeyboardRightShift:
            return 344;
        case UIKeyboardHIDUsageKeyboardRightControl:
            return 345;
        case UIKeyboardHIDUsageKeyboardRightAlt:
            return 346;
        case UIKeyboardHIDUsageKeyboardRightGUI:
            return 347;
        default:
            return -1;
    }
}

static int glfw_modifiers(UIKeyModifierFlags flags) {
    int modifiers = 0;
    if (flags & UIKeyModifierShift) modifiers |= 0x0001;
    if (flags & UIKeyModifierControl) modifiers |= 0x0002;
    if (flags & UIKeyModifierAlternate) modifiers |= 0x0004;
    if (flags & UIKeyModifierCommand) modifiers |= 0x0008;
    if (flags & UIKeyModifierAlphaShift) modifiers |= 0x0010;
    return modifiers;
}

static void push_characters(NSString *characters) {
    for (NSUInteger index = 0; index < characters.length; index++) {
        unichar character = [characters characterAtIndex:index];
        if (character < 0x20 || character == 0x7F) continue;
        if (character >= 0xF700 && character <= 0xF8FF) continue;  // UIKeyInput* arrows/F-keys
        int codepoint = character;
        if (CFStringIsSurrogateHighCharacter(character) && index + 1 < characters.length) {
            unichar low = [characters characterAtIndex:index + 1];
            if (CFStringIsSurrogateLowCharacter(low)) {
                codepoint = (int)CFStringGetLongCharacterForSurrogatePair(character, low);
                index++;
            }
        }
        sk_input_push_char(codepoint);
    }
}

/// `emitCharacters` is NO for pressesChanged (an already-held key's force or modifiers changed, not a repeat): emitting
/// would type twice.
static BOOL push_key_event(UIKey *key, int action, BOOL emitCharacters) {
    if (!key) return NO;
    int glfwKey = glfw_key_code(key.keyCode);
    if (glfwKey >= 0) sk_input_push_key(glfwKey, action, glfw_modifiers(key.modifierFlags));
    if (emitCharacters && action != 0 && key.characters.length > 0) push_characters(key.characters);
    return glfwKey >= 0 || key.characters.length > 0;
}

@interface EAGLView : UIView
@property (nonatomic, weak) GameViewController *inputDelegate;
@end
@implementation EAGLView
+ (Class)layerClass {
    return [CAEAGLLayer class];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.inputDelegate touchesBegan:touches withEvent:event];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.inputDelegate touchesMoved:touches withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.inputDelegate touchesEnded:touches withEvent:event];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.inputDelegate touchesCancelled:touches withEvent:event];
}
@end

typedef NS_ENUM(NSInteger, SKLoginMode);

static UIColor *skBrand(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1];
}
static UIColor *skBrandSurface(void) { return skBrand(0x262626); }
static UIColor *skBrandSurfaceElevated(void) { return skBrand(0x303030); }
static UIColor *skBrandTextSecondary(void) { return skBrand(0xA6A6A6); }
static UIColor *skBrandPink(void) { return skBrand(0xAB4A81); }
static UIColor *skBrandPinkText(void) { return skBrand(0xE08BBB); }
static UIColor *skBrandError(void) { return skBrand(0xFF7B72); }

@interface GameViewController () <SKTouchControlOverlayDelegate, UIPointerInteractionDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIView *surfaceView;
@property (nonatomic, strong) SKTouchControlOverlay *touchControls;
@property (nonatomic, strong) SKLayoutLibrary *layoutLibrary;
@property (nonatomic, strong) UIButton *editLayoutButton;
@property (nonatomic, strong) UIButton *keyboardButton;
@property (nonatomic, strong) SKKeyboardBridge *keyboardBridge;
@property (nonatomic, assign) CGSize lastDrawableSize;
@property (nonatomic, assign) CGFloat renderScaleFactor;
@property (nonatomic, assign) CGFloat layoutRenderScale;  // the resolution slider's value
@property (nonatomic, assign) BOOL gfxOffscreen;          // the offscreen pass is on (see SKGfxSettings.h)
@property (nonatomic, strong) UIView *fpsPill;
@property (nonatomic, strong) UILabel *fpsLabel;
/// The art the game selected as its window cursor (glfw_ios.m), hotspot on the last pointer point; a mouse's own
/// pointer is hidden meanwhile.
@property (nonatomic, strong) UIImageView *cursorView;
@property (nonatomic, strong) UIImageView *awtView;  // the editors' Swing windows, over the surface
@property (nonatomic, strong) UIImage *gameCursorImage;
@property (nonatomic, assign) CGPoint gameCursorHotspot;
@property (nonatomic, strong) UIPointerInteraction *pointerInteraction;
@property (nonatomic, assign) BOOL cursorShownState;
@property (nonatomic, assign) CGPoint cursorPoint;
@property (nonatomic, assign) BOOL cursorSeen;
@property (nonatomic, strong) NSTimer *fpsTimer;
@property (nonatomic, assign) BOOL chromeDragActive;  // a chrome button's drag has passed the tap slop
@property (nonatomic, assign) uint64_t fpsLastFrames;
@property (nonatomic, assign) NSTimeInterval fpsLastTime;
@property (nonatomic, strong) UILabel *bootStatus;
@property (nonatomic, strong) UIView *bootOverlay;
@property (nonatomic, strong) UIView *signInOverlay;
@property (nonatomic, strong) UIImageView *signInQR;
@property (nonatomic, strong) UIStackView *signInRow;
@property (nonatomic, strong) UIStackView *signInText;
@property (nonatomic, strong) UILabel *signInBody;
@property (nonatomic, strong) UIStackView *signInForm;
@property (nonatomic, strong) UILabel *signInFormTitle;
@property (nonatomic, strong) UILabel *signInFormMessage;
@property (nonatomic, strong) UITextField *signInUsername;
@property (nonatomic, strong) UITextField *signInPassword;
@property (nonatomic, strong) UITextField *signInCode;
@property (nonatomic, strong) UIButton *signInFormPrimary;
@property (nonatomic, copy)
    NSString *signInFormKind;  // "credentials", "guard-device", "guard-email", or nil for the QR code
@property (nonatomic, copy) NSString *signInURL;
@property (nonatomic, assign) UIBackgroundTaskIdentifier signInTask;
@property (nonatomic, strong) SKBrandLogoView *spinner;
@property (nonatomic, strong) UITouch *primaryTouch;
@property (nonatomic, assign) BOOL jvmKicked;
@property (nonatomic, strong) UIAlertController *jitWaitAlert;
@property (nonatomic, assign) BOOL jitWaitCancelled;
@property (nonatomic, strong) NSTimer *heapWatchdog;
@property (nonatomic, strong) NSTimer *bootWatchdog;
@property (nonatomic, assign) BOOL bootWatchdogPaused;
@property (nonatomic, strong) UIButton *controlsToggle;
@property (nonatomic, assign) int primaryTouchButton;
@property (nonatomic, assign) unsigned pointerButtons;
@property (nonatomic, assign) BOOL primaryTouchIsPointer;
@end

@implementation GameViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    EAGLView *surfaceView = [[EAGLView alloc] initWithFrame:self.view.bounds];
    surfaceView.inputDelegate = self;
    self.surfaceView = surfaceView;
    self.surfaceView.autoresizingMask = UIViewAutoresizingNone;
    self.surfaceView.backgroundColor = UIColor.blackColor;
    self.surfaceView.multipleTouchEnabled = YES;
    [self.view addSubview:self.surfaceView];

    gEAGLLayer = (CAEAGLLayer *)self.surfaceView.layer;
    gEAGLLayer.opaque = YES;
    // Render scale is a framebuffer divisor, in place before the first renderbufferStorage or SK reads the full size
    // during init and lays its HUD out for a framebuffer that no longer exists. Set via the view's contentScaleFactor,
    // never the layer: UIKit re-applies it to layer.contentsScale on window join and layout, silently resetting a
    // direct write to full resolution.
    self.layoutRenderScale = self.editorClass.length ? [self editorRenderScale] : [SKTouchLayout loadLayout].renderScale;
    [self applyGfxConfig];
    self.surfaceView.contentScaleFactor = self.renderScaleFactor;
    NSLog(@"[gl] render scale %.2f -> contentsScale %.2f%@", self.layoutRenderScale, self.renderScaleFactor,
          self.gfxOffscreen ? @" (offscreen pass)" : @"");
    gEAGLLayer.drawableProperties =
        @{kEAGLDrawablePropertyRetainedBacking: @(NO), kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8};

    // The flag latches once per process: a second launch would skip the render-ready callback and leave the boot
    // overlay up.
    sk_gl_reset_render_ready();
    gEAGLContext = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES3];
    if (!gEAGLContext) {
        gEAGLContext = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    }
    [EAGLContext setCurrentContext:gEAGLContext];

    glGenRenderbuffers(1, &gRenderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);

    // Sized to the surface, not the view: with "avoid screen edges" they differ and controls would sit outside the
    // game.
    self.touchControls = [[SKTouchControlOverlay alloc] initWithFrame:self.surfaceView.frame];
    self.touchControls.delegate = self;
    [self.view addSubview:self.touchControls];
    self.layoutLibrary = [[SKLayoutLibrary alloc] initWithPresenter:self overlay:self.touchControls];
    __weak typeof(self) weakLibraryOwner = self;
    self.touchControls.layoutLibraryHandler = ^{ [weakLibraryOwner.layoutLibrary show]; };

    self.keyboardBridge = [[SKKeyboardBridge alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.keyboardBridge];

    self.editLayoutButton = [self chromeButtonWithSymbol:@"gearshape" action:@selector(onToggleEditLayout)];
    self.keyboardButton = [self chromeButtonWithSymbol:@"keyboard" action:@selector(onToggleKeyboard)];
    // Shortcut for the editor's "Show Controls" switch.
    self.controlsToggle = [self chromeButtonWithSymbol:@"eye" action:@selector(onToggleControls)];
    [self refreshControlsToggleIcon];
    // The combat buttons follow the game (a level or not); the bootstrap reports it from the game's JVM thread.
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(combatStateDidChange:)
                                               name:SKCombatStateDidChangeNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(pauseBootWatchdog)
                                               name:UIApplicationDidEnterBackgroundNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(resumeBootWatchdog)
                                               name:UIApplicationWillEnterForegroundNotification
                                             object:nil];
    // Low Power Mode can come on in the middle of a game; it holds the shader effects back.
    __weak typeof(self) weakSelf = self;
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                  typeof(self) game = weakSelf;
                                                  if (game && SKGfxShaderEffects()) [game touchOverlayDidChangeGfx:game.touchControls];
                                                }];
    [self migrateChromeLayoutOnce];
    [self setupFpsPill];
    if (self.editorClass.length) [self setupEditorMode];

    UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:self
                                                                                action:@selector(handlePointerHover:)];
    [self.surfaceView addGestureRecognizer:hover];
    self.pointerInteraction = [[UIPointerInteraction alloc] initWithDelegate:self];
    [self.surfaceView addInteraction:self.pointerInteraction];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(gameCursorDidChange:)
                                               name:SKGameCursorDidChangeNotification
                                             object:nil];

    // Scroll wheel / two-finger trackpad: a pan restricted to discrete scroll fires only for real scroll input, so it
    // cannot swallow touches.
    UIPanGestureRecognizer *scroll = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(handleScroll:)];
    scroll.allowedScrollTypesMask = UIScrollTypeMaskDiscrete;
    scroll.allowedTouchTypes = @[];  // scroll devices only, never fingers
    [self.surfaceView addGestureRecognizer:scroll];
    [self setupGameControllers];
    [gEAGLContext renderbufferStorage:GL_RENDERBUFFER fromDrawable:gEAGLLayer];

    glGenFramebuffers(1, &gFramebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, gFramebuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, gRenderbuffer);

    glGenRenderbuffers(1, &gDepthRenderbuffer);

    GLint width, height;
    glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &width);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &height);

    glBindRenderbuffer(GL_RENDERBUFFER, gDepthRenderbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, width, height);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);

    glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
    [self setDrawableSize:CGSizeMake(width, height)];
    [EAGLContext setCurrentContext:nil];

    self.bootOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    self.bootOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.bootOverlay.backgroundColor = UIColor.blackColor;
    UIImageView *bootBackground = [[UIImageView alloc] initWithImage:[UIImage imageNamed:[SKEventTheme bootBackgroundName]]];
    bootBackground.contentMode = UIViewContentModeScaleAspectFill;
    bootBackground.clipsToBounds = YES;
    bootBackground.frame = self.bootOverlay.bounds;
    bootBackground.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.bootOverlay addSubview:bootBackground];
    UIView *bootScrim = [[UIView alloc] initWithFrame:self.bootOverlay.bounds];
    bootScrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bootScrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    [self.bootOverlay addSubview:bootScrim];
    [self.view addSubview:self.bootOverlay];

    self.bootStatus = [[UILabel alloc] init];
    self.bootStatus.text = NSLocalizedString(@"Starting Java runtime…", nil);
    self.bootStatus.textColor = UIColor.whiteColor;
    self.bootStatus.font = [UIFont systemFontOfSize:14];
    self.bootStatus.textAlignment = NSTextAlignmentCenter;
    self.bootStatus.numberOfLines = 0;
    self.bootStatus.translatesAutoresizingMaskIntoConstraints = NO;
    [self.bootOverlay addSubview:self.bootStatus];

    // The brand glyph is the loader: it assembles, then loops until the game's first frame.
    self.spinner = [[SKBrandLogoView alloc] init];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [self.spinner startAnimating];
    [self.bootOverlay addSubview:self.spinner];

    [NSLayoutConstraint activateConstraints:@[
        [self.spinner.widthAnchor constraintEqualToConstant:72],
        [self.spinner.heightAnchor constraintEqualToAnchor:self.spinner.widthAnchor multiplier:SKBrandLogoBox.height / SKBrandLogoBox.width],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.bootOverlay.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.bootOverlay.centerYAnchor constant:-20],
        [self.bootStatus.centerXAnchor constraintEqualToAnchor:self.bootOverlay.centerXAnchor],
        [self.bootStatus.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:16],
        [self.bootStatus.leadingAnchor constraintEqualToAnchor:self.bootOverlay.leadingAnchor constant:32],
        [self.bootStatus.trailingAnchor constraintEqualToAnchor:self.bootOverlay.trailingAnchor constant:-32],
    ]];

    self.signInTask = UIBackgroundTaskInvalid;

    [SKNativeBridge setBootStatusHandler:^(NSString *message) {
      weakSelf.bootStatus.text = message;
      // A first launch downloads for minutes while status keeps arriving: only silence of kBootTimeout is a stall.
      if (weakSelf.bootWatchdog.valid) [weakSelf startBootWatchdog];
    }];

    [SKNativeBridge setRenderReadyHandler:^{
      [SKEventMusic stop];
      [UIApplication sharedApplication].idleTimerDisabled = YES;
      [weakSelf.bootWatchdog invalidate];
      weakSelf.bootWatchdog = nil;
      weakSelf.bootWatchdogPaused = NO;
      // A sign-in that ended without hideSignIn (failed, timed out, fell through to web logon) would keep the screen
      // portrait.
      [weakSelf endPortraitSignInPhase];
      [UIView animateWithDuration:0.3
          animations:^{ weakSelf.bootOverlay.alpha = 0; }
          completion:^(BOOL finished) {
            [weakSelf.spinner stopAnimating];
            [weakSelf.bootOverlay removeFromSuperview];
          }];
    }];

    [SKNativeBridge
        setShowSignInHandler:^(NSString *url, NSString *modules) { [weakSelf showSignInURL:url modules:modules]; }];

    [SKNativeBridge setHideSignInHandler:^{ [weakSelf hideSignIn]; }];

    [SKNativeBridge setShowSignInFormHandler:^(NSString *kind, NSString *detail, BOOL retry) {
      [weakSelf showSignInFormKind:kind detail:detail retry:retry];
    }];
}

- (void)setupGameControllers {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self
               selector:@selector(controllerConnected:)
                   name:GCControllerDidConnectNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(controllerDisconnected:)
                   name:GCControllerDidDisconnectNotification
                 object:nil];
    for (GCController *controller in GCController.controllers) {
        [self registerController:controller];
    }
    [self refreshGamepadPresence];
}

- (void)controllerConnected:(NSNotification *)notification {
    [self registerController:notification.object];
    [self refreshGamepadPresence];
}

- (void)controllerDisconnected:(NSNotification *)notification {
    [self unregisterController:notification.object];
    [self refreshGamepadPresence];
}

- (void)refreshGamepadPresence {
    BOOL present = NO;
    for (GCController *controller in GCController.controllers) {
        if (controller.extendedGamepad) {
            present = YES;
            break;
        }
    }
    sk_gamepad_set_physical_active(present);
}

- (void)registerController:(GCController *)controller {
    GCExtendedGamepad *gamepad = controller.extendedGamepad;
    if (!gamepad) return;

    gamepad.leftShoulder.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonLeftBumper, pressed);
    };
    gamepad.rightShoulder.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonRightBumper, pressed);
    };
    gamepad.leftTrigger.valueChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_axis(SKGamepadAxisLeftTrigger, value * 2.0f - 1.0f);
    };
    gamepad.rightTrigger.valueChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_axis(SKGamepadAxisRightTrigger, value * 2.0f - 1.0f);
    };
    gamepad.buttonOptions.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonBack, pressed);
    };
    gamepad.buttonMenu.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonStart, pressed);
    };
    gamepad.buttonHome.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonGuide, pressed);
    };
    gamepad.buttonA.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonA, pressed);
    };
    gamepad.buttonB.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonB, pressed);
    };
    gamepad.buttonX.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonX, pressed);
    };
    gamepad.buttonY.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonY, pressed);
    };
    gamepad.dpad.up.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonDpadUp, pressed);
    };
    gamepad.dpad.right.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonDpadRight, pressed);
    };
    gamepad.dpad.down.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonDpadDown, pressed);
    };
    gamepad.dpad.left.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonDpadLeft, pressed);
    };
    // GCControllerDirectionPad reports +1 up; GLFW, Android and our touch sticks are up-negative, so flip Y or a
    // controller drives the wrong way.
    gamepad.leftThumbstick.valueChangedHandler = ^(GCControllerDirectionPad *stick, float xValue, float yValue) {
      sk_gamepad_set_axis(SKGamepadAxisLeftX, fabsf(xValue) < SKAxisDeadzone ? 0.0f : xValue);
      sk_gamepad_set_axis(SKGamepadAxisLeftY, fabsf(yValue) < SKAxisDeadzone ? 0.0f : -yValue);
    };
    gamepad.rightThumbstick.valueChangedHandler = ^(GCControllerDirectionPad *stick, float xValue, float yValue) {
      sk_gamepad_set_axis(SKGamepadAxisRightX, fabsf(xValue) < SKAxisDeadzone ? 0.0f : xValue);
      sk_gamepad_set_axis(SKGamepadAxisRightY, fabsf(yValue) < SKAxisDeadzone ? 0.0f : -yValue);
    };
    gamepad.leftThumbstickButton.pressedChangedHandler = ^(GCControllerButtonInput *button, float value, BOOL pressed) {
      sk_gamepad_set_button(SKGamepadButtonLeftThumb, pressed);
    };
    gamepad.rightThumbstickButton.pressedChangedHandler =
        ^(GCControllerButtonInput *button, float value, BOOL pressed) {
          sk_gamepad_set_button(SKGamepadButtonRightThumb, pressed);
        };
}

- (void)unregisterController:(GCController *)controller {
    GCExtendedGamepad *gamepad = controller.extendedGamepad;
    gamepad.leftShoulder.pressedChangedHandler = nil;
    gamepad.rightShoulder.pressedChangedHandler = nil;
    gamepad.leftTrigger.valueChangedHandler = nil;
    gamepad.rightTrigger.valueChangedHandler = nil;
    gamepad.buttonOptions.pressedChangedHandler = nil;
    gamepad.buttonMenu.pressedChangedHandler = nil;
    gamepad.buttonHome.pressedChangedHandler = nil;
    gamepad.buttonA.pressedChangedHandler = nil;
    gamepad.buttonB.pressedChangedHandler = nil;
    gamepad.buttonX.pressedChangedHandler = nil;
    gamepad.buttonY.pressedChangedHandler = nil;
    gamepad.dpad.up.pressedChangedHandler = nil;
    gamepad.dpad.right.pressedChangedHandler = nil;
    gamepad.dpad.down.pressedChangedHandler = nil;
    gamepad.dpad.left.pressedChangedHandler = nil;
    gamepad.leftThumbstick.valueChangedHandler = nil;
    gamepad.rightThumbstick.valueChangedHandler = nil;
    gamepad.leftThumbstickButton.pressedChangedHandler = nil;
    gamepad.rightThumbstickButton.pressedChangedHandler = nil;
}

/// Uses the size recorded at the last drawable build, never GL: this runs on the main thread per touch move while SK's
/// render thread has gEAGLContext current, and two threads on one EAGLContext corrupt the driver heap (the libmalloc
/// "corruption of free block" aborts in AppleMetalGLRenderer).
- (void)setDrawableSize:(CGSize)size {
    self.lastDrawableSize = size;
    sk_gl_set_drawable_size((int)size.width, (int)size.height);
}

- (CGFloat)pointToPixelScale {
    CGFloat width = self.surfaceView.bounds.size.width;
    if (width <= 0 || self.lastDrawableSize.width <= 0) return self.surfaceView.contentScaleFactor;
    CGFloat gameWidth = self.lastDrawableSize.width;
    if (self.gfxOffscreen) {
        // The drawable is native-sized; the game believes it is the scene's size (the full size with Sharp HUD).
        int gameW, gameH;
        SKGfxGameSize((int)self.lastDrawableSize.width, (int)self.lastDrawableSize.height,
                      (float)self.layoutRenderScale, SKGfxSharpHud(), &gameW, &gameH);
        gameWidth = gameW;
    }
    return gameWidth / width;
}

- (void)pushCursorAtPoint:(CGPoint)point {
    self.cursorPoint = point;
    self.cursorSeen = YES;
    [self placeCursorView];
    CGFloat scale = [self pointToPixelScale];
    sk_input_push_cursor((int)lround(point.x * scale), (int)lround(point.y * scale));
}

- (void)handlePointerHover:(UIHoverGestureRecognizer *)hover {
    [self pushCursorAtPoint:[hover locationInView:self.surfaceView]];
}

- (void)sendCursorForTouch:(UITouch *)touch {
    [self pushCursorAtPoint:[touch locationInView:self.surfaceView]];
}

- (void)handleScroll:(UIPanGestureRecognizer *)recognizer API_AVAILABLE(ios(13.4)) {
    CGPoint delta = [recognizer translationInView:self.surfaceView];
    // ~16pt per notch. Only consumed whole notches are subtracted: zeroing the translation drops the remainder, and a
    // device reporting under a notch per event would never scroll.
    static const CGFloat kPointsPerNotch = 16.0;
    int ticks = (int)(delta.y / kPointsPerNotch);
    if (ticks == 0) return;

    [recognizer setTranslation:CGPointMake(delta.x, delta.y - ticks * kPointsPerNotch) inView:self.surfaceView];
    sk_input_push_scroll(ticks);
}

- (void)syncPointerButtons:(unsigned)mask {
    unsigned pressed, released;
    SKMouseButtonChanges(self.pointerButtons, mask, &pressed, &released);
    self.pointerButtons = mask;
    for (int button = 0; button < 3; button++) {
        if (released & (1u << button)) sk_input_push_mouse_button(button, NO);
        if (pressed & (1u << button)) sk_input_push_mouse_button(button, YES);
    }
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    if (self.primaryTouch) {
        if (self.primaryTouchIsPointer && touch.type == UITouchTypeIndirectPointer) {
            [self sendCursorForTouch:touch];
            [self syncPointerButtons:(unsigned)event.buttonMask];
        }
        return;
    }
    self.primaryTouch = touch;
    self.primaryTouchIsPointer = touch.type == UITouchTypeIndirectPointer;
    [self sendCursorForTouch:touch];
    if (self.primaryTouchIsPointer) {
        self.pointerButtons = 0;
        [self syncPointerButtons:(unsigned)event.buttonMask ?: 1u];
    } else {
        self.primaryTouchButton = 0;
        if (self.touchControls.layout.controlsEnabled) SKStrafeSetTapping(YES);
        sk_input_push_mouse_button(0, YES);
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.primaryTouch && [touches containsObject:self.primaryTouch]) {
        [self sendCursorForTouch:self.primaryTouch];
        if (self.primaryTouchIsPointer && event.buttonMask != 0) {
            [self syncPointerButtons:(unsigned)event.buttonMask];
        }
    }
}

- (void)endPrimaryTouch:(NSSet<UITouch *> *)touches {
    if (!self.primaryTouch || ![touches containsObject:self.primaryTouch]) return;
    [self sendCursorForTouch:self.primaryTouch];
    if (self.primaryTouchIsPointer) {
        [self syncPointerButtons:0];
    } else {
        sk_input_push_mouse_button(self.primaryTouchButton, NO);
        SKStrafeSetTapping(NO);
    }
    self.primaryTouch = nil;
    self.primaryTouchButton = 0;
    self.primaryTouchIsPointer = NO;
    SKStrafeReassert();
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self endPrimaryTouch:touches];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self endPrimaryTouch:touches];
}

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *press in presses) handled |= push_key_event(press.key, 1, YES);
    if (!handled) [super pressesBegan:presses withEvent:event];
}

- (void)pressesChanged:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *press in presses) handled |= push_key_event(press.key, 2, NO);
    if (!handled) [super pressesChanged:presses withEvent:event];
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    BOOL handled = NO;
    for (UIPress *press in presses) handled |= push_key_event(press.key, 0, NO);
    if (!handled) [super pressesEnded:presses withEvent:event];
}

- (void)pressesCancelled:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    [self pressesEnded:presses withEvent:event];
}

#pragma mark - Steam sign-in

/// Rows of '1' (dark) and '0', a white 4-module quiet zone, an integer pixel size per module so scaling never blurs an
/// edge.
static UIImage *skQRImage(NSString *modules) {
    NSMutableArray<NSString *> *rows = [NSMutableArray array];
    NSUInteger cols = 0;
    for (NSString *row in [modules componentsSeparatedByString:@"\n"]) {
        if (row.length == 0) continue;
        [rows addObject:row];
        cols = MAX(cols, row.length);
    }
    if (rows.count == 0 || cols == 0) return nil;

    const NSUInteger quiet = 4;
    NSUInteger totalW = cols + 2 * quiet, totalH = rows.count + 2 * quiet;
    NSUInteger px = MAX(1, 480 / MAX(totalW, totalH));

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx =
        CGBitmapContextCreate(NULL, totalW * px, totalH * px, 8, 0, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) return nil;

    CGContextSetGrayFillColor(ctx, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, totalW * px, totalH * px));
    CGContextSetGrayFillColor(ctx, 0, 1);
    for (NSUInteger r = 0; r < rows.count; r++) {
        NSString *row = rows[r];
        for (NSUInteger c = 0; c < row.length; c++) {
            if ([row characterAtIndex:c] != '1') continue;
            CGContextFillRect(ctx, CGRectMake((c + quiet) * px, (totalH - 1 - (r + quiet)) * px, px, px));
        }
    }
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cg) return nil;
    UIImage *image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return image;
}

- (void)buildSignInOverlay {
    UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = skBrandSurfaceElevated();
    card.layer.cornerRadius = 16;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [overlay addSubview:card];

    UIImageView *qr = [[UIImageView alloc] init];
    qr.contentMode = UIViewContentModeScaleAspectFit;
    qr.layer.magnificationFilter = kCAFilterNearest;
    qr.layer.cornerRadius = 6;
    qr.clipsToBounds = YES;
    qr.isAccessibilityElement = YES;
    qr.accessibilityLabel = NSLocalizedString(@"Steam sign-in QR code", nil);
    qr.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [qr.widthAnchor constraintEqualToConstant:200],
        [qr.heightAnchor constraintEqualToConstant:200],
    ]];

    UILabel *title = [[UILabel alloc] init];
    title.text = NSLocalizedString(@"Sign in to Steam", nil);
    title.textColor = UIColor.whiteColor;
    title.font = SKTitleFont(17);

    UILabel *body = [[UILabel alloc] init];
    body.text =
        NSLocalizedString(@"Scan this code with the Steam mobile app on another device and approve the sign-in, or "
                          @"open the Steam app on this one.",
                          nil);
    body.textColor = skBrandTextSecondary();
    body.font = [UIFont systemFontOfSize:14];
    body.numberOfLines = 0;

    UIButtonConfiguration *openConfig = [UIButtonConfiguration filledButtonConfiguration];
    openConfig.title = NSLocalizedString(@"Open Steam app", nil);
    openConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    openConfig.baseBackgroundColor = skBrandPink();
    openConfig.baseForegroundColor = UIColor.whiteColor;
    UIButton *open = [UIButton buttonWithConfiguration:openConfig primaryAction:nil];
    [open addTarget:self action:@selector(onSignInOpenSteam) forControlEvents:UIControlEventTouchUpInside];

    UIButtonConfiguration *cancelConfig = [UIButtonConfiguration plainButtonConfiguration];
    cancelConfig.title = NSLocalizedString(@"Cancel", nil);
    cancelConfig.baseForegroundColor = skBrandPinkText();
    UIButton *cancel = [UIButton buttonWithConfiguration:cancelConfig primaryAction:nil];
    [cancel addTarget:self action:@selector(onSignInCancel) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[open, cancel]];
    buttons.spacing = 8;
    buttons.alignment = UIStackViewAlignmentCenter;

    UIButtonConfiguration *passwordConfig = [UIButtonConfiguration plainButtonConfiguration];
    passwordConfig.title = NSLocalizedString(@"Use username and password", nil);
    passwordConfig.baseForegroundColor = skBrandPinkText();
    UIButton *usePassword = [UIButton buttonWithConfiguration:passwordConfig primaryAction:nil];
    [usePassword addTarget:self action:@selector(onSignInUsePassword) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[title, body, buttons, usePassword]];
    text.axis = UILayoutConstraintAxisVertical;
    text.alignment = UIStackViewAlignmentLeading;
    text.spacing = 12;
    NSLayoutConstraint *textWidth = [text.widthAnchor constraintEqualToConstant:300];
    textWidth.priority = UILayoutPriorityDefaultHigh;
    textWidth.active = YES;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[qr, text]];
    row.spacing = 24;
    row.alignment = UIStackViewAlignmentCenter;
    UIStackView *form = [self buildSignInForm];

    // One shows at a time; a stack skips the hidden one, so the card is sized by what is on screen.
    UIStackView *container = [[UIStackView alloc] initWithArrangedSubviews:@[row, form]];
    container.axis = UILayoutConstraintAxisVertical;
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:container];

    UILayoutGuide *safe = overlay.safeAreaLayoutGuide;
    NSLayoutConstraint *centerY = [card.centerYAnchor constraintEqualToAnchor:overlay.centerYAnchor];
    centerY.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        centerY,
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:8],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:overlay.keyboardLayoutGuide.topAnchor constant:-12],
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor constant:16],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-16],
        [container.topAnchor constraintEqualToAnchor:card.topAnchor constant:24],
        [container.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-24],
        [container.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:24],
        [container.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-24],
    ]];

    self.signInOverlay = overlay;
    self.signInQR = qr;
    self.signInBody = body;
    self.signInRow = row;
    self.signInText = text;
    [self updateSignInLayout];
}

- (void)updateSignInLayout {
    if (!self.signInRow) return;
    BOOL portrait = self.view.bounds.size.width < self.view.bounds.size.height;
    self.signInRow.axis = portrait ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.signInRow.spacing = portrait ? 20 : 24;
    self.signInText.alignment = portrait ? UIStackViewAlignmentCenter : UIStackViewAlignmentLeading;
    self.signInBody.textAlignment = portrait ? NSTextAlignmentCenter : NSTextAlignmentNatural;
}

/// Called again each time Steam rotates the challenge, so it updates the one overlay in place.
- (void)showSignInURL:(NSString *)url modules:(NSString *)modules {
    if ([SKNativeBridge signInCancelled]) return;
    UIImage *image = skQRImage(modules);
    if (!image) {
        NSLog(@"[GameVC] Unusable QR grid; cancelling sign-in");
        [SKNativeBridge cancelSignIn];
        return;
    }
    if (!self.signInOverlay) [self buildSignInOverlay];
    self.signInURL = url;
    self.signInQR.image = image;
    if (!self.signInOverlay.superview) [self.view addSubview:self.signInOverlay];
    [self.view bringSubviewToFront:self.signInOverlay];
    if (![SKNativeBridge signInPasswordRequested]) [self showSignInQRRow];
    [self beginSignInBackgroundTask];
}

/// Approving in the Steam app (or reading a Steam Guard code there) backgrounds this one. The window
/// iOS grants is short, so frenchpress starts again if the connection dies meanwhile.
- (void)beginSignInBackgroundTask {
    if (self.signInTask != UIBackgroundTaskInvalid) return;
    __weak typeof(self) weakSelf = self;
    self.signInTask =
        [UIApplication.sharedApplication beginBackgroundTaskWithName:@"SKapsule steam sign-in"
                                                   expirationHandler:^{ [weakSelf endSignInBackgroundTask]; }];
}

#pragma mark - Username and password sign-in

- (UITextField *)signInFieldWithPlaceholder:(NSString *)placeholder {
    UITextField *field = [[UITextField alloc] init];
    field.backgroundColor = skBrandSurface();
    field.textColor = UIColor.whiteColor;
    field.layer.cornerRadius = 10;
    field.attributedPlaceholder =
        [[NSAttributedString alloc] initWithString:placeholder
                                        attributes:@{NSForegroundColorAttributeName: skBrandTextSecondary()}];
    field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    field.leftViewMode = UITextFieldViewModeAlways;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.spellCheckingType = UITextSpellCheckingTypeNo;
    field.keyboardType = UIKeyboardTypeASCIICapable;
    field.keyboardAppearance = UIKeyboardAppearanceDark;
    field.delegate = self;
    field.translatesAutoresizingMaskIntoConstraints = NO;
    [field.heightAnchor constraintEqualToConstant:44].active = YES;
    return field;
}

- (UIStackView *)buildSignInForm {
    UILabel *title = [[UILabel alloc] init];
    title.text = NSLocalizedString(@"Sign in to Steam", nil);
    title.textColor = UIColor.whiteColor;
    title.font = SKTitleFont(17);

    UILabel *message = [[UILabel alloc] init];
    message.textColor = skBrandTextSecondary();
    message.font = [UIFont systemFontOfSize:14];
    message.numberOfLines = 0;

    UITextField *username = [self signInFieldWithPlaceholder:NSLocalizedString(@"Steam account name", nil)];
    username.textContentType = UITextContentTypeUsername;
    username.returnKeyType = UIReturnKeyNext;

    UITextField *password = [self signInFieldWithPlaceholder:NSLocalizedString(@"Password", nil)];
    password.textContentType = UITextContentTypePassword;
    password.secureTextEntry = YES;
    password.returnKeyType = UIReturnKeyGo;

    UITextField *code = [self signInFieldWithPlaceholder:NSLocalizedString(@"Steam Guard code", nil)];
    code.textContentType = UITextContentTypeOneTimeCode;
    code.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    code.returnKeyType = UIReturnKeyGo;

    UIButtonConfiguration *primaryConfig = [UIButtonConfiguration filledButtonConfiguration];
    primaryConfig.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    primaryConfig.baseBackgroundColor = skBrandPink();
    primaryConfig.baseForegroundColor = UIColor.whiteColor;
    UIButton *primary = [UIButton buttonWithConfiguration:primaryConfig primaryAction:nil];
    [primary addTarget:self action:@selector(onSignInFormSubmit) forControlEvents:UIControlEventTouchUpInside];

    UIButtonConfiguration *backConfig = [UIButtonConfiguration plainButtonConfiguration];
    backConfig.title = NSLocalizedString(@"Use QR code instead", nil);
    backConfig.baseForegroundColor = skBrandPinkText();
    UIButton *back = [UIButton buttonWithConfiguration:backConfig primaryAction:nil];
    [back addTarget:self action:@selector(onSignInUseQR) forControlEvents:UIControlEventTouchUpInside];

    UIButtonConfiguration *cancelConfig = [UIButtonConfiguration plainButtonConfiguration];
    cancelConfig.title = NSLocalizedString(@"Cancel", nil);
    cancelConfig.baseForegroundColor = skBrandPinkText();
    UIButton *cancel = [UIButton buttonWithConfiguration:cancelConfig primaryAction:nil];
    [cancel addTarget:self action:@selector(onSignInCancel) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *form = [[UIStackView alloc]
        initWithArrangedSubviews:@[title, message, username, password, code, primary, back, cancel]];
    form.axis = UILayoutConstraintAxisVertical;
    form.spacing = 10;
    form.hidden = YES;
    NSLayoutConstraint *width = [form.widthAnchor constraintEqualToConstant:300];
    width.priority = UILayoutPriorityDefaultHigh;
    width.active = YES;

    self.signInForm = form;
    self.signInFormTitle = title;
    self.signInFormMessage = message;
    self.signInUsername = username;
    self.signInPassword = password;
    self.signInCode = code;
    self.signInFormPrimary = primary;
    return form;
}

static NSString *skSignInFailureText(NSString *detail) {
    if (detail.length == 0) return nil;
    if ([detail isEqualToString:@"password"]) return NSLocalizedString(@"Wrong account name or password.", nil);
    if ([detail isEqualToString:@"RateLimitExceeded"] || [detail isEqualToString:@"AccountLoginDeniedThrottle"]) {
        return NSLocalizedString(@"Steam is limiting sign-in attempts. Wait a few minutes and try again.", nil);
    }
    return NSLocalizedString(@"Steam did not accept the sign-in. Check your connection and try again.", nil);
}

- (void)showSignInQRRow {
    self.signInFormKind = nil;
    self.signInForm.hidden = YES;
    self.signInRow.hidden = NO;
    [self.signInOverlay endEditing:YES];
}

- (void)showSignInFormKind:(NSString *)kind detail:(NSString *)detail retry:(BOOL)retry {
    if ([SKNativeBridge signInCancelled]) return;
    if (!self.signInOverlay) [self buildSignInOverlay];
    BOOL showing = [self.signInFormKind isEqualToString:kind] && !self.signInForm.hidden;
    if (showing && detail.length == 0 && !retry && self.signInFormPrimary.enabled) return;
    if (!self.signInOverlay.superview) [self.view addSubview:self.signInOverlay];
    [self.view bringSubviewToFront:self.signInOverlay];
    [self beginSignInBackgroundTask];
    [self presentSignInFormKind:kind detail:detail retry:retry];
}

- (void)presentSignInFormKind:(NSString *)kind detail:(NSString *)detail retry:(BOOL)retry {
    BOOL guard = [kind hasPrefix:@"guard"];
    self.signInFormKind = kind;
    self.signInRow.hidden = YES;
    self.signInForm.hidden = NO;
    self.signInUsername.hidden = guard;
    self.signInPassword.hidden = guard;
    self.signInCode.hidden = !guard;
    for (UIControl *control in @[self.signInUsername, self.signInPassword, self.signInCode, self.signInFormPrimary]) {
        control.enabled = YES;
    }
    self.signInPassword.text = nil;
    self.signInCode.text = nil;

    NSString *text;
    UIColor *color = skBrandTextSecondary();
    UIButtonConfiguration *primary = self.signInFormPrimary.configuration;
    if (guard) {
        BOOL email = [kind isEqualToString:@"guard-email"];
        NSString *ask =
            !email ? NSLocalizedString(@"Enter the Steam Guard code from the Steam app.", nil)
            : detail.length
                ? [NSString stringWithFormat:NSLocalizedString(@"Enter the code Steam emailed to %@.", nil), detail]
                : NSLocalizedString(@"Enter the code Steam emailed to you.", nil);
        text = retry ? [NSString stringWithFormat:@"%@ %@", NSLocalizedString(@"That code was not accepted.", nil), ask]
                     : ask;
        if (retry) color = skBrandError();
        primary.title = NSLocalizedString(@"Continue", nil);
    } else {
        NSString *failure = skSignInFailureText(detail);
        text = failure
                   ?: NSLocalizedString(@"Sign in with your Steam account name and password. The password is only used "
                                        @"to sign in and is never saved.",
                                        nil);
        if (failure) color = skBrandError();
        primary.title = NSLocalizedString(@"Sign in", nil);
    }
    self.signInFormMessage.text = text;
    self.signInFormMessage.textColor = color;
    self.signInFormPrimary.configuration = primary;
    [(guard ? self.signInCode
            : (self.signInUsername.text.length ? self.signInPassword : self.signInUsername)) becomeFirstResponder];
}

- (void)onSignInUsePassword {
    [SKNativeBridge setPasswordSignInRequested:YES];
    [self presentSignInFormKind:@"credentials" detail:nil retry:NO];
}

- (void)onSignInUseQR {
    [SKNativeBridge setPasswordSignInRequested:NO];
    self.signInPassword.text = nil;
    self.signInCode.text = nil;
    self.signInQR.image = nil;
    [self showSignInQRRow];
}

- (void)onSignInFormSubmit {
    BOOL guard = [self.signInFormKind hasPrefix:@"guard"];
    NSString *waiting;
    if (guard) {
        NSString *code =
            [self.signInCode.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (code.length == 0) return;
        [SKNativeBridge submitSignInGuardCode:code];
        waiting = NSLocalizedString(@"Checking the code…", nil);
    } else {
        NSString *username =
            [self.signInUsername.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *password = self.signInPassword.text ?: @"";
        if (username.length == 0 || password.length == 0) {
            self.signInFormMessage.text = NSLocalizedString(@"Enter your Steam account name and password.", nil);
            return;
        }
        [SKNativeBridge submitSignInUsername:username password:password];
        self.signInPassword.text = nil;
        waiting = NSLocalizedString(@"Signing in…", nil);
    }
    self.signInFormMessage.text = waiting;
    self.signInFormMessage.textColor = skBrandTextSecondary();
    for (UIControl *control in @[self.signInUsername, self.signInPassword, self.signInCode, self.signInFormPrimary]) {
        control.enabled = NO;
    }
    [self.signInOverlay endEditing:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (field == self.signInUsername) {
        [self.signInPassword becomeFirstResponder];
    } else {
        [self onSignInFormSubmit];
    }
    return NO;
}

- (void)hideSignIn {
    [self.signInOverlay endEditing:YES];
    self.signInPassword.text = nil;
    self.signInCode.text = nil;
    self.signInFormKind = nil;
    self.signInForm.hidden = YES;
    self.signInRow.hidden = NO;
    [self.signInOverlay removeFromSuperview];
    self.signInURL = nil;
    [self endSignInBackgroundTask];
    [self endPortraitSignInPhase];
}

/// iOS does not re-evaluate supported orientations itself (see the launcher's enforcePortraitOrientation).
- (void)endPortraitSignInPhase {
    if (!self.signInInPortrait) return;
    self.signInInPortrait = NO;
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowScene *scene = self.view.window.windowScene;
    if (scene) {
        UIWindowSceneGeometryPreferencesIOS *landscape = [[UIWindowSceneGeometryPreferencesIOS alloc]
            initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscape];
        [scene requestGeometryUpdateWithPreferences:landscape errorHandler:nil];
    }
}

- (void)endSignInBackgroundTask {
    if (self.signInTask == UIBackgroundTaskInvalid) return;
    [UIApplication.sharedApplication endBackgroundTask:self.signInTask];
    self.signInTask = UIBackgroundTaskInvalid;
}

- (void)onSignInOpenSteam {
    NSURL *url = self.signInURL ? [NSURL URLWithString:self.signInURL] : nil;
    if (!url) return;
    [UIApplication.sharedApplication openURL:url
                                     options:@{UIApplicationOpenURLOptionUniversalLinksOnly: @YES}
                           completionHandler:^(BOOL opened) {
                             if (opened) return;
                             self.signInBody.text =
                                 NSLocalizedString(@"The Steam app did not open. Scan the code from another device "
                                                   @"that has the Steam app, or install Steam on this one.",
                                                   nil);
                           }];
}

- (void)onSignInCancel {
    [SKNativeBridge cancelSignIn];
    [self hideSignIn];
}

/// UIKit's landscape safe area insets both sides for symmetry and reserves the whole home-indicator strip (118 of 2556
/// px horizontally, 63 px vertically on an iPhone 15 Pro). Inset the sensor-housing edge only and give the others a
/// small corner allowance: ~0.29 x cornerRadius just touches the corner arc (Android uses radius/3 and stays clear);
/// going under trades a few clipped corner pixels for many rendered ones.
- (UIEdgeInsets)gameSafeAreaInsets {
    // Shared with the standalone editor: both must inset the overlay identically or a control lands elsewhere in play.
    return SKGameSafeAreaInsets(self.view);
}

/// The editors are desktop windows: they run on a screen about 240 dpi wide (the buffer shrinks, the overlay stretches it back).
- (CGFloat)editorRenderScale {
    return 1.0 / MIN(MAX(UIScreen.mainScreen.scale / 1.5, 1.0), 2.5);
}

- (void)setupEditorMode {
    self.awtView = [[UIImageView alloc] initWithFrame:self.surfaceView.frame];
    self.awtView.userInteractionEnabled = NO;
    self.awtView.contentMode = UIViewContentModeScaleToFill;
    [self.view insertSubview:self.awtView aboveSubview:self.surfaceView];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(awtFrameDidChange:)
                                               name:SKAwtFrameDidChangeNotification
                                             object:nil];
    // Swing has no touch scrolling: two fingers moving up or down turn the mouse wheel. UIKit cancels the first finger's press.
    UIPanGestureRecognizer *scroll = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleEditorScroll:)];
    scroll.minimumNumberOfTouches = 2;
    scroll.maximumNumberOfTouches = 2;
    scroll.allowedTouchTypes = @[@(UITouchTypeDirect)];
    [self.surfaceView addGestureRecognizer:scroll];
}

- (void)awtFrameDidChange:(NSNotification *)note {
    UIImage *image = note.userInfo[@"image"];
    if (image) self.awtView.image = image;
}

- (void)handleEditorScroll:(UIPanGestureRecognizer *)recognizer {
    CGPoint delta = [recognizer translationInView:self.surfaceView];
    static const CGFloat kPointsPerNotch = 40.0;
    int ticks = (int)(delta.y / kPointsPerNotch);
    if (ticks == 0) return;
    [recognizer setTranslation:CGPointMake(delta.x, delta.y - ticks * kPointsPerNotch) inView:self.surfaceView];
    sk_input_push_scroll(ticks);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    BOOL avoidEdges = NO;
    id val = [[NSUserDefaults standardUserDefaults] objectForKey:@"avoid_screen_edges"];
    // The editors' overlay covers the whole screen, so the surface must too.
    if (val && !self.editorClass.length) {
        avoidEdges = [val boolValue];
    }

    CGRect bounds = self.view.bounds;
    if (avoidEdges) {
        bounds = UIEdgeInsetsInsetRect(bounds, [self gameSafeAreaInsets]);
    }
    self.surfaceView.frame = bounds;
    self.awtView.frame = bounds;
    [self applyGfxConfig];

    self.touchControls.frame = bounds;
    [self layoutChromeButtons];
    [self layoutFpsPill];

    // Re-assert on every layout: UIKit resets it from the screen scale; cheap, not GL.
    if (self.renderScaleFactor > 0) self.surfaceView.contentScaleFactor = self.renderScaleFactor;

    [self updateSignInLayout];

    // The surface can still change after the JVM started: the safe area settles late, and the portrait sign-in ends. The
    // game is told the new size at once, so the drawable must follow. Rebuilt here until the render thread takes the
    // context (two threads on one context corrupt the driver heap), then by it, as for the resolution slider.
    CGSize target = CGSizeMake(round(bounds.size.width * self.renderScaleFactor),
                               round(bounds.size.height * self.renderScaleFactor));
    BOOL portraitSignIn = self.jvmKicked && bounds.size.width <= bounds.size.height;
    // Rebuilding the renderbuffer re-enters layout: do nothing unless the target moved, or this spins forever.
    BOOL moved = !portraitSignIn && !CGSizeEqualToSize(target, self.lastDrawableSize);
    sk_gl_lock_handover();
    if (moved && sk_gl_context_taken()) {
        [self setDrawableSize:target];
        sk_gl_request_resize();
    } else if (moved && gEAGLContext) {
        [EAGLContext setCurrentContext:gEAGLContext];
        [self setDrawableSize:target];

        glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
        [gEAGLContext renderbufferStorage:GL_RENDERBUFFER fromDrawable:gEAGLLayer];

        if (gDepthRenderbuffer) {
            glBindFramebuffer(GL_FRAMEBUFFER, gFramebuffer);
            GLint width, height;
            glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &width);
            glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &height);

            glBindRenderbuffer(GL_RENDERBUFFER, gDepthRenderbuffer);
            glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, width, height);
            glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);
            glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, gDepthRenderbuffer);
            glBindRenderbuffer(GL_RENDERBUFFER, gRenderbuffer);
        }

        // Hand the context back: nothing else on the main thread may inherit the renderer's.
        [EAGLContext setCurrentContext:nil];
    }
    sk_gl_unlock_handover();
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self becomeFirstResponder];
    if (!self.jvmKicked) {
        self.jvmKicked = YES;
        [self startJVM];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self resignFirstResponder];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

static BOOL skJITReady(void) {
    // TXM-aware: on iOS 26 it reports ready only with a debugger running the JIT script (StikJIT) attached; plain Xcode
    // lldb would crash at BreakGetJITMapping.
    return isJITEnabled(NO);
}

- (void)startJVM {
    if (skJITReady() || [[NSUserDefaults standardUserDefaults] boolForKey:@"debug_skip_wait_jit"]) {
        [self launchJVMNow];
    } else {
        [self waitForJITThenLaunch];
    }
}

- (void)waitForJITThenLaunch {
    self.bootStatus.text = NSLocalizedString(@"Waiting for JIT…", nil);
    [self.spinner startAnimating];

    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:NSLocalizedString(@"Waiting for JIT", nil)
                         message:
                             SKBuiltinJIT.selected
                                 ? NSLocalizedString(
                                       @"Spiral Knights needs JIT. SKapsule is enabling it now. If your VPN app opens, "
                                       @"connect it and come back; the game continues automatically.",
                                       nil)
                                 : NSLocalizedString(
                                       @"Spiral Knights needs JIT. Approve the request in StikDebug and the game "
                                       @"continues automatically.",
                                       nil)
                  preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", nil)
                                              style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *action) {
                                              __strong typeof(weakSelf) self = weakSelf;
                                              if (!self) return;
                                              if (self.jvmKicked) return;  // too late to leave: the JVM is up
                                              self.jitWaitCancelled = YES;
                                              self.jitWaitAlert = nil;
                                              [self dismissViewControllerAnimated:YES completion:nil];
                                            }]];
    self.jitWaitAlert = alert;
    [self presentViewController:alert animated:YES completion:nil];

    [SKBuiltinJIT requestJITWithFailure:^(NSString *message) {
      __strong typeof(weakSelf) self = weakSelf;
      if (self.jitWaitAlert != alert) return;  // already cancelled or granted
      alert.title = NSLocalizedString(@"Couldn't enable JIT", nil);
      alert.message = message;
    }];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      while (!skJITReady()) {
          __strong typeof(weakSelf) self = weakSelf;
          if (!self || self.jitWaitCancelled) return;
          usleep(200 * 1000);
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.jitWaitCancelled) return;
        [self finishJITWaitAndLaunch];
      });
    });
}

- (void)finishJITWaitAndLaunch {
    // UIKit drops a dismissal that arrives while the alert is still animating in, which would leave it over the running
    // game.
    if (self.jitWaitAlert.beingPresented) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
          __strong typeof(weakSelf) self = weakSelf;
          if (self && !self.jitWaitCancelled) [self finishJITWaitAndLaunch];
        });
        return;
    }
    [self.jitWaitAlert dismissViewControllerAnimated:YES completion:nil];
    self.jitWaitAlert = nil;
    [self launchJVMNow];
}

- (void)launchJVMNow {
    self.bootStatus.text = NSLocalizedString(@"Launching Spiral Knights…", nil);
    [self.spinner startAnimating];

    BOOL isSteam = (self.loginMode == 1);  // SKLoginModeSteam
    // Deliberately unscaled: this sizes Cacio's virtual AWT screen (dialogs, cursor), which must not shrink with the
    // divisor.
    CGSize surfaceSize = self.surfaceView.frame.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    // The editors' screen is the shrunk drawable: their windows are laid out for it.
    if (self.editorClass.length) scale *= self.layoutRenderScale;
    int w = (int)(surfaceSize.width * scale);
    int h = (int)(surfaceSize.height * scale);
    // Always landscape: a portrait start (the Steam sign-in) must not size the virtual screen with portrait edges.
    if (w < h) {
        int t = w;
        w = h;
        h = t;
    }
    // The editors' frame has a title bar that the overlay crops, so the screen is taller by that much.
    if (self.editorClass.length) h += 35;

    [self startHeapWatchdog];

    // The block gets the only copy; the property must not keep the password for the session.
    NSString *webUser = self.webUser ?: @"";
    __block NSString *webPass = self.webPass ?: @"";
    NSString *loginHost = self.loginHost ?: @"";
    NSString *editorClass = self.editorClass ?: @"";
    self.webPass = nil;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      // Before the JVM: getdown runs inside SkBootstrap, so a jar dropped here is refetched this launch.
      [SKInstaller repairGameJars];
      [SKInstaller repairUnpackedResources];
      dispatch_async(dispatch_get_main_queue(), ^{
        [self startBootWatchdog];
        [self watchForUnservicedJITTrap];
      });
      if (editorClass.length) {
          setenv("SK_EDITOR_CLASS", editorClass.UTF8String, 1);
          setenv("SK_EDITOR_JAR", SKEditorsPack.jarPath.UTF8String, 1);
      } else {
          unsetenv("SK_EDITOR_CLASS");
          unsetenv("SK_EDITOR_JAR");
      }
      int ret = launchJVM(webUser, webPass, loginHost, isSteam, w, h);
      webPass = nil;
      NSLog(@"[GameVC] JVM exited with code %d", ret);
      if (ret != 0) {
          SKReportFailure(
              @"jvm_exit", [NSString stringWithFormat:@"JVM exited with code %d", ret],
              @{@"exit_code": @(ret).stringValue});
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        self.bootStatus.text = [NSString stringWithFormat:NSLocalizedString(@"JVM exited (code %d)", nil), ret];
        [self.spinner stopAnimating];
        [SKEventMusic stop];
        [self endPortraitSignInPhase];
      });
    });
}

// Three crashes had one cause with different victims (G1's nmethod table, the GL driver's object table, libmalloc's
// freelist: "memory corruption of free block"). Walking the zone on a timer brackets the corruption to a window to
// correlate with the log.
#pragma mark - Chrome buttons

static NSString *const kChromePrefsKey = @"game_chrome_prefs";
static const CGFloat kChromeDragSlop = 20.0f;

static const CGFloat kChromeButtonSize = 44.0f;

/// Default centres (fractions of the surface) of the chrome row, on ESC's line: ESC, gear, Show Controls, keyboard.
/// Android holds the same numbers (GameActivity.kt).
static const CGFloat kChromeY = 0.05f;
static const CGFloat kChromeGearX = 0.2553f;
static const CGFloat kChromeControlsX = 0.3058f;
static const CGFloat kChromeKeyboardX = 0.3563f;

- (UIButton *)chromeButtonWithSymbol:(NSString *)symbolName action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [self setChromeSymbol:symbolName onButton:button];
    button.tintColor = UIColor.whiteColor;
    // The touch buttons' idle fill (SKButtonControl), so both read at the same opacity.
    button.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.60];
    button.layer.cornerRadius = 12;
    // Same hairline edge the touch buttons carry (SKButtonControl).
    button.layer.borderWidth = 1.0f;
    button.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    button.frame = CGRectMake(0, 0, kChromeButtonSize, kChromeButtonSize);

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(handleChromeDrag:)];
    [button addGestureRecognizer:pan];

    [self.view addSubview:button];
    return button;
}

- (void)setChromeSymbol:(NSString *)symbolName onButton:(UIButton *)button {
    [button setImage:[UIImage systemImageNamed:symbolName] forState:UIControlStateNormal];
}

- (void)chromePositionForKey:(NSString *)key defaultX:(CGFloat)dx defaultY:(CGFloat)dy into:(CGPoint *)out {
    NSDictionary *prefs = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kChromePrefsKey];
    NSNumber *x = prefs[[key stringByAppendingString:@"_x"]];
    NSNumber *y = prefs[[key stringByAppendingString:@"_y"]];
    out->x = x ? x.doubleValue : dx;
    out->y = y ? y.doubleValue : dy;
}

/** The row changed from two text buttons to three squares: old saved positions would keep the spread-out layout. */
- (void)migrateChromeLayoutOnce {
    static NSString *const kLayoutVersionKey = @"game_chrome_layout_version";
    static const NSInteger kLayoutVersion = 6;

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults integerForKey:kLayoutVersionKey] >= kLayoutVersion) return;
    [defaults removeObjectForKey:kChromePrefsKey];
    [defaults setInteger:kLayoutVersion forKey:kLayoutVersionKey];
}

- (void)layoutChromeButtons {
    CGRect bounds = self.surfaceView.frame;
    if (CGRectIsEmpty(bounds)) return;

    // The same opacity the touch buttons are drawn at, including the editor's boost while arranging.
    CGFloat alpha = MAX(self.touchControls.effectiveOpacity, 0.2);
    CGPoint fraction;

    CGFloat defaultY = kChromeY;

    [self chromePositionForKey:@"gear" defaultX:kChromeGearX defaultY:defaultY into:&fraction];
    self.editLayoutButton.center = CGPointMake(CGRectGetMinX(bounds) + bounds.size.width * fraction.x,
                                               CGRectGetMinY(bounds) + bounds.size.height * fraction.y);
    self.editLayoutButton.alpha = alpha;

    [self chromePositionForKey:@"controls" defaultX:kChromeControlsX defaultY:defaultY into:&fraction];
    self.controlsToggle.center = CGPointMake(CGRectGetMinX(bounds) + bounds.size.width * fraction.x,
                                             CGRectGetMinY(bounds) + bounds.size.height * fraction.y);
    self.controlsToggle.alpha = alpha;

    [self chromePositionForKey:@"kb" defaultX:kChromeKeyboardX defaultY:defaultY into:&fraction];
    self.keyboardButton.center = CGPointMake(CGRectGetMinX(bounds) + bounds.size.width * fraction.x,
                                             CGRectGetMinY(bounds) + bounds.size.height * fraction.y);
    self.keyboardButton.alpha = alpha;
}

- (void)touchOverlayDidChangeAppearance:(SKTouchControlOverlay *)overlay {
    [self layoutChromeButtons];
    [self refreshControlsToggleIcon];
}

- (void)combatStateDidChange:(NSNotification *)note {
    [self.touchControls applyCombatState:[note.userInfo[@"state"] intValue]];
}

- (void)onToggleControls {
    [self.touchControls toggleControlsEnabled];
    [self refreshControlsToggleIcon];
    [self layoutChromeButtons];
}

- (void)refreshControlsToggleIcon {
    [self setChromeSymbol:self.touchControls.controlsEnabled ? @"eye" : @"eye.slash" onButton:self.controlsToggle];
}

- (void)handleChromeDrag:(UIPanGestureRecognizer *)pan {
    // Only movable while laying out controls, so a mis-swipe during play still presses.
    if (!self.touchControls.isEditing) return;

    UIView *button = pan.view;
    CGPoint translation = [pan translationInView:self.view];
    if (pan.state == UIGestureRecognizerStateBegan) self.chromeDragActive = NO;

    if (pan.state == UIGestureRecognizerStateChanged) {
        // The slop only separates tap from drag; after it the button follows the finger exactly (applying it to every
        // move stepped in jumps).
        if (!self.chromeDragActive && hypot(translation.x, translation.y) < kChromeDragSlop) return;
        self.chromeDragActive = YES;
        button.center = CGPointMake(button.center.x + translation.x, button.center.y + translation.y);
        [pan setTranslation:CGPointZero inView:self.view];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (self.chromeDragActive) [self persistChromePosition:button];
        self.chromeDragActive = NO;
    }
}

- (void)persistChromePosition:(UIView *)button {
    CGRect bounds = self.surfaceView.frame;
    if (CGRectIsEmpty(bounds)) return;
    NSString *key = @"kb";
    if (button == self.editLayoutButton) {
        key = @"gear";
    } else if (button == self.controlsToggle) {
        key = @"controls";
    }

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *prefs = [([defaults dictionaryForKey:kChromePrefsKey] ?: @{}) mutableCopy];
    prefs[[key stringByAppendingString:@"_x"]] = @((button.center.x - CGRectGetMinX(bounds)) / bounds.size.width);
    prefs[[key stringByAppendingString:@"_y"]] = @((button.center.y - CGRectGetMinY(bounds)) / bounds.size.height);
    [defaults setObject:prefs forKey:kChromePrefsKey];
}

- (void)onToggleEditLayout {
    [self.touchControls toggleEditMode];
    [self setChromeSymbol:self.touchControls.isEditing ? @"checkmark" : @"gearshape" onButton:self.editLayoutButton];
    [self refreshControlsToggleIcon];
    [self layoutChromeButtons];
}

- (void)onToggleKeyboard {
    [self.keyboardBridge toggle];
}

/// With the offscreen pass the layer stays native-sized and the pass scales; otherwise Core Animation upscales a
/// smaller layer.
- (void)applyGfxConfig {
    float scale = self.editorClass.length ? 1.0f : (float)self.layoutRenderScale;
    int sharpen = SKGfxSharpenPercent();
    BOOL hud = SKGfxSharpHud();
    BOOL fx = !self.editorClass.length && SKGfxShaderEffects() && !SKLowPowerMode();  // the effect chain would redirect the canvas's viewport
    self.gfxOffscreen = !self.editorClass.length && SKGfxUsesOffscreen(scale, sharpen, hud, fx);
    CGFloat screenScale = UIScreen.mainScreen.scale;
#if TARGET_OS_SIMULATOR
    // GL ES is drawn by one CPU thread here, so the surface is the smallest the game's windows fit in (578 px high).
    if (!self.editorClass.length && !getenv("SK_SIM_FULL_RES")) {
        CGSize points = UIScreen.mainScreen.bounds.size;
        screenScale = MIN(screenScale, 600.0 / MIN(points.width, points.height));
        if (!hud) scale = 1.0f;
    }
#endif
    // The editors' 3D view stays at full resolution; only their Swing screen is shrunk.
    self.renderScaleFactor = screenScale * (self.gfxOffscreen || self.editorClass.length ? 1.0 : scale);
    CGSize bounds = self.surfaceView.bounds.size;
    sk_gl_set_gfx_fx_quality(SKGfxFxQuality());
    sk_gl_set_gfx_fx(fx);
    sk_gl_set_gfx_config(self.gfxOffscreen, scale, sharpen / 100.0f, hud, (int)lround(bounds.width * screenScale),
                         (int)lround(bounds.height * screenScale));
}

- (void)touchOverlayDidChangeGfx:(SKTouchControlOverlay *)overlay {
    [self touchOverlay:overlay didChangeRenderScale:self.layoutRenderScale];
}

- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeFpsVisible:(BOOL)visible {
    [self setFpsVisible:visible];
}

- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeCursorVisible:(BOOL)visible {
    [self placeCursorView];
}

/// Re-inset the surface now, then hand the render thread the new size as the resolution slider does.
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeAvoidEdges:(BOOL)avoid {
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];  // viewDidLayoutSubviews reads the setting and resizes the surface and the overlay
    CGSize bounds = self.surfaceView.bounds.size;
    [self setDrawableSize:CGSizeMake(round(bounds.width * self.renderScaleFactor),
                                     round(bounds.height * self.renderScaleFactor))];
    if (self.jvmKicked) sk_gl_request_resize();
    [self placeCursorView];
}

#pragma mark Mouse cursor

/// Game pixels scaled to points, hotspot on the game's cursor point; hidden until the setting is on and the game has
/// art and a position; never takes touches.
- (void)placeCursorView {
    BOOL show = SKShowMouseCursor() && self.cursorSeen && self.gameCursorImage != nil;
    if (!self.cursorView) {
        self.cursorView = [[UIImageView alloc] init];
        self.cursorView.userInteractionEnabled = NO;
        self.cursorView.isAccessibilityElement = NO;
        [self.view addSubview:self.cursorView];
    }
    if (self.cursorView.image != self.gameCursorImage) self.cursorView.image = self.gameCursorImage;
    self.cursorView.hidden = !show;
    if (show != self.cursorShownState) {
        self.cursorShownState = show;
        [self.pointerInteraction
                invalidate];  // pointerInteraction:styleForRegion: hides a mouse's own pointer while shown
    }
    if (!show) return;
    CGFloat pixelsPerPoint = MAX([self pointToPixelScale], 0.01);
    CGSize size =
        CGSizeMake(self.gameCursorImage.size.width / pixelsPerPoint, self.gameCursorImage.size.height / pixelsPerPoint);
    CGPoint tip = [self.surfaceView convertPoint:self.cursorPoint toView:self.view];
    self.cursorView.frame = CGRectMake(tip.x - self.gameCursorHotspot.x / pixelsPerPoint,
                                       tip.y - self.gameCursorHotspot.y / pixelsPerPoint, size.width, size.height);
    // Just above the game, not the front: boot, sign-in and the editor panels must stay over it.
    [self.view insertSubview:self.cursorView aboveSubview:self.surfaceView];
}

- (void)gameCursorDidChange:(NSNotification *)note {
    self.gameCursorImage = note.userInfo[@"image"];
    self.gameCursorHotspot = [note.userInfo[@"hotspot"] CGPointValue];
    [self placeCursorView];
}

- (UIPointerStyle *)pointerInteraction:(UIPointerInteraction *)interaction styleForRegion:(UIPointerRegion *)region {
    BOOL gameCursorShown =
        SKShowMouseCursor() && self.cursorSeen && self.gameCursorImage != nil;  // as placeCursorView shows it
    return gameCursorShown ? [UIPointerStyle hiddenPointerStyle] : nil;
}

#pragma mark FPS counter

/// Above the game, so its own screenshots never contain it; reads the swap hook's frame count twice a second.
- (void)setupFpsPill {
    self.fpsPill = [[UIView alloc] init];
    self.fpsPill.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    self.fpsPill.layer.cornerRadius = 6;
    self.fpsPill.userInteractionEnabled = NO;
    self.fpsLabel = [[UILabel alloc] init];
    self.fpsLabel.textColor = UIColor.whiteColor;
    self.fpsLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    self.fpsLabel.text = @"FPS --";
    self.fpsLabel.isAccessibilityElement = NO;
    [self.fpsPill addSubview:self.fpsLabel];
    [self.view addSubview:self.fpsPill];
    [self setFpsVisible:SKGfxShowFps()];
}

- (void)setFpsVisible:(BOOL)visible {
    [self.fpsTimer invalidate];
    self.fpsTimer = nil;
    self.fpsPill.hidden = !visible;
    if (!visible) return;
    self.fpsLastTime = 0;
    __weak typeof(self) weakSelf = self;
    self.fpsTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                    repeats:YES
                                                      block:^(NSTimer *timer) { [weakSelf updateFps]; }];
}

- (void)updateFps {
    uint64_t frames = sk_gfx_frame_count();
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (self.fpsLastTime > 0 && now > self.fpsLastTime) {
        int fps = (int)lround((double)(frames - self.fpsLastFrames) / (now - self.fpsLastTime));
        self.fpsLabel.text = [NSString stringWithFormat:@"FPS %d", fps];
    }
    self.fpsLastFrames = frames;
    self.fpsLastTime = now;
}

- (void)layoutFpsPill {
    CGSize text = [@"FPS 999" sizeWithAttributes:@{NSFontAttributeName: self.fpsLabel.font}];
    CGFloat padX = 6, padY = 1;
    self.fpsLabel.frame = CGRectMake(padX, padY, ceil(text.width), ceil(text.height));
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat width = ceil(text.width) + 2 * padX;
    CGFloat left = MAX(CGRectGetMinX(self.surfaceView.frame), safe.left);
    CGFloat right = MIN(CGRectGetMaxX(self.surfaceView.frame), self.view.bounds.size.width - safe.right);
    CGFloat x = left + (right - left - width) * 0.5f;
    CGFloat y = safe.top + 1;
    self.fpsPill.frame = CGRectMake(x, y, width, ceil(text.height) + 2 * padY);
    [self.view bringSubviewToFront:self.fpsPill];
}

- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeRenderScale:(CGFloat)renderScale {
    self.layoutRenderScale = renderScale;
    [self applyGfxConfig];
    // UIKit, not GL: safe on the main thread, and what CoreAnimation hands to renderbufferStorage:fromDrawable:.
    self.surfaceView.contentScaleFactor = self.renderScaleFactor;

    CGSize bounds = self.surfaceView.bounds.size;
    [self setDrawableSize:CGSizeMake(round(bounds.width * self.renderScaleFactor),
                                     round(bounds.height * self.renderScaleFactor))];

    // The rebuild must run on the context's owner; before the JVM there is no render thread, so do it inline via
    // layout.
    if (self.jvmKicked)
        sk_gl_request_resize();
    else
        [self.view setNeedsLayout];
}

/**
 * The overlay is dismissed only by the first frame, so a client dying earlier (broken resource jar, exception inside
 * SK) would leave the last getdown status forever.
 */
- (void)startBootWatchdog {
    static const NSTimeInterval kBootTimeout = 90.0;
    [self.bootWatchdog invalidate];
    __weak typeof(self) weakSelf = self;
    self.bootWatchdog = [NSTimer scheduledTimerWithTimeInterval:kBootTimeout
                                                        repeats:NO
                                                          block:^(NSTimer *timer) { [weakSelf onBootTimedOut]; }];
}

/// A suspended app makes no progress, and its overdue timer would fire the moment it returns.
- (void)pauseBootWatchdog {
    if (!self.bootWatchdog.valid) return;
    [self.bootWatchdog invalidate];
    self.bootWatchdogPaused = YES;
}

- (void)resumeBootWatchdog {
    if (!self.bootWatchdogPaused) return;
    self.bootWatchdogPaused = NO;
    [self startBootWatchdog];
}

/// Unanswered JIT request (skInstallJITTrapGuard): the JVM waits, and goes on by itself once JIT is enabled properly.
- (void)watchForUnservicedJITTrap {
    __weak typeof(self) weakSelf = self;
    __block int seen = 0;
    __block int quietTicks = 0;  // ticks, not time: a suspended app must not look like an answered one
    [NSTimer scheduledTimerWithTimeInterval:0.5
                                    repeats:YES
                                      block:^(NSTimer *timer) {
                                        typeof(self) self = weakSelf;
                                        if (!self || !self.bootOverlay.superview) {
                                            [timer invalidate];
                                            return;
                                        }
                                        int unanswered = skJITTrapsUnansweredCount();
                                        if (unanswered == seen) {
                                            if (seen == 0 || ++quietTicks < 6) return;
                                            [timer invalidate];
                                            self.bootStatus.text =
                                                NSLocalizedString(@"Launching Spiral Knights…", nil);
                                            [self.spinner startAnimating];
                                            [self startBootWatchdog];
                                            return;
                                        }
                                        BOOL first = seen == 0;
                                        seen = unanswered;
                                        quietTicks = 0;
                                        if (!first) return;
                                        [self.bootWatchdog invalidate];
                                        self.bootStatus.text = NSLocalizedString(
                                            @"JIT was not enabled: the game asked for its JIT memory and "
                                            @"nothing answered.\nIn StikDebug, import skapsule-jit.js and "
                                            @"assign it to SKapsule, then enable JIT again.",
                                            nil);
                                        [self.spinner stopAnimating];
                                        [SKEventMusic stop];
                                      }];
}

- (void)onBootTimedOut {
    if (!self.bootOverlay.superview) return;  // first frame arrived; nothing to report
    // The Steam sign-in can legitimately sit unanswered.
    if (self.signInOverlay.superview) {
        [self startBootWatchdog];
        return;
    }
    self.bootStatus.text = NSLocalizedString(@"Spiral Knights did not finish starting.\n"
                                             @"Share Logs from the launcher sidebar to report it.",
                                             nil);
    [self.spinner stopAnimating];
    [SKEventMusic stop];
    SKReportFailure(@"boot_timeout", @"no first frame or progress within 90s of JVM launch", nil);
}

- (void)startHeapWatchdog {
    if (self.heapWatchdog) return;
    __weak typeof(self) weakSelf = self;
    __block int tick = 0;
    // 1s while the scene loads: every corruption crash so far landed in the first ~10s of GL activity, which 5s barely
    // sampled.
    self.heapWatchdog =
        [NSTimer scheduledTimerWithTimeInterval:1.0
                                        repeats:YES
                                          block:^(NSTimer *timer) {
                                            if (!weakSelf) {
                                                [timer invalidate];
                                                return;
                                            }
                                            ++tick;
                                            BOOL settled = tick > 60;
                                            if (settled && (tick % 5)) return;

                                            task_vm_info_data_t info;
                                            mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
                                            if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) ==
                                                KERN_SUCCESS) {
                                                NSLog(@"[mem] t=%ds footprint=%lluMB available=%lluMB", tick,
                                                      (unsigned long long)(info.phys_footprint >> 20),
                                                      (unsigned long long)(os_proc_available_memory() >> 20));
                                            }
                                          }];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    NSLog(@"[mem] *** memory warning, available=%lluMB ***", (unsigned long long)(os_proc_available_memory() >> 20));
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    return UIRectEdgeAll;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return self.signInInPortrait ? UIInterfaceOrientationMaskPortrait : UIInterfaceOrientationMaskLandscape;
}

- (void)dealloc {
    [self.heapWatchdog invalidate];
    [self.bootWatchdog invalidate];
    if (_signInTask != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:_signInTask];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    for (GCController *controller in GCController.controllers) {
        [self unregisterController:controller];
    }
    sk_gamepad_set_virtual_active(NO);
}

@end
