#import "SKNewsArt.h"

#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>

#import "SKGfxSettings.h"

typedef struct {
    float size[2], beforeSize[2], afterSize[2];
    float progress;
} SKWaveUniforms;

// Keep in step with Android's NewsArtView.kt. At progress 0 and 1 it leaves picture and text as they are.
static NSString *const kWaveSource = @""
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct Uniforms { packed_float2 size, beforeSize, afterSize; float progress; };\n"
    "constant float TAU = 6.28318530718, SOFT = 0.34, SWING = 0.10;\n"
    "constant float2 PUSH = float2(0.16, 0.0);\n"
    "vertex float4 wave_vertex(uint i [[vertex_id]]) {\n"
    "    return float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.0, 1.0);\n"
    "}\n"
    "static float2 cover(float2 uv, float2 size, float2 picture, float zoom) {\n"
    "    float box = size.x / size.y;\n"
    "    float ratio = picture.x / picture.y;\n"
    "    float2 part = box > ratio ? float2(1.0, ratio / box) : float2(box / ratio, 1.0);\n"
    "    return clamp((uv - 0.5) * part / zoom + 0.5, 0.002, 0.998);\n"
    "}\n"
    "fragment float4 wave_fragment(float4 at [[position]], constant Uniforms &u [[buffer(0)]],\n"
    "                              texture2d<float> before [[texture(0)]], texture2d<float> after [[texture(1)]],\n"
    "                              texture2d<float> oldText [[texture(2)]], texture2d<float> newText [[texture(3)]]) {\n"
    "    constexpr sampler s(filter::linear, address::clamp_to_edge);\n"
    "    constexpr sampler t(filter::linear, address::clamp_to_zero);\n"
    "    float2 size = u.size, uv = at.xy / size;\n"
    "    float progress = u.progress;\n"
    "    float swing = 0.065 * sin(TAU * (uv.y * 0.80 + progress * 0.70))\n"
    "        + 0.035 * sin(TAU * (uv.y * 1.90 - progress * 1.10));\n"
    "    float front = mix(-SOFT - SWING, 1.0 + SWING, progress);\n"
    "    float passed = 1.0 - smoothstep(front, front + SOFT, 1.0 - uv.x + swing);\n"
    "    float crest = 4.0 * passed * (1.0 - passed);\n"
    "    float2 ripple = float2(0.0, 0.018 * crest * sin(TAU * (uv.x * 1.5 + uv.y + progress)));\n"
    "    float2 leaving = uv + PUSH * passed + ripple, arriving = uv - PUSH * (1.0 - passed) + ripple;\n"
    "    float4 c = mix(before.sample(s, cover(leaving, size, u.beforeSize, 1.0 + 0.06 * passed)),\n"
    "                   after.sample(s, cover(arriving, size, u.afterSize, 1.0 + 0.12 * (1.0 - passed))), passed);\n"
    "    c.rgb += c.a * 0.10 * crest * (1.0 - c.rgb);\n"
    // The old text is gone where the crest is highest and the new one comes after it: two at once cannot be read.
    "    float4 text = oldText.sample(t, leaving) * (1.0 - smoothstep(0.0, 0.5, passed))\n"
    "        + newText.sample(t, arriving) * smoothstep(0.5, 1.0, passed);\n"
    "    return text + c * (1.0 - text.a);\n"
    "}\n";

@implementation SKNewsArtView {
    NSMutableDictionary<NSString *, UIImage *> *_pictures;
    NSMutableDictionary<NSString *, id<MTLTexture>> *_textures;
    NSMapTable<UIView *, id<MTLTexture>> *_texts;  // only while the card turns

    UIImageView *_before, *_after;
    UIView *_page, *_next;
    NSString *_url, *_nextURL;
    CGFloat _progress;
    SKNewsMotion _turning;  // chosen while the card rests and kept until it rests again

    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipeline;  // nil until compiled, and where Metal is missing
    id<MTLTexture> _none;
    CAMetalLayer *_metal;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    _pictures = [NSMutableDictionary dictionary];
    _textures = [NSMutableDictionary dictionary];
    _texts = [NSMapTable strongToStrongObjectsMapTable];
    _before = [self addPicture];
    _after = [self addPicture];
    [self prepareMetal];
    return self;
}

- (UIImageView *)addPicture {
    UIImageView *view = [[UIImageView alloc] init];
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.clipsToBounds = YES;
    [self addSubview:view];
    return view;
}

- (void)prepareMetal {
    _device = MTLCreateSystemDefaultDevice();
    _queue = [_device newCommandQueue];
    if (!_queue) return;
    _none = [self textureOfWidth:1 height:1 drawing:nil];
    _metal = [CAMetalLayer layer];
    _metal.device = _device;
    _metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    _metal.colorspace = srgb;
    CGColorSpaceRelease(srgb);
    _metal.opaque = NO;
    _metal.hidden = YES;
    // The views and this layer trade places in one transaction, or the card would flash.
    _metal.presentsWithTransaction = YES;
    [self.layer addSublayer:_metal];

    __weak typeof(self) weakSelf = self;
    id<MTLDevice> device = _device;
    [device newLibraryWithSource:kWaveSource options:nil completionHandler:^(id<MTLLibrary> library, NSError *error) {
      MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
      d.vertexFunction = [library newFunctionWithName:@"wave_vertex"];
      d.fragmentFunction = [library newFunctionWithName:@"wave_fragment"];
      d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
      id<MTLRenderPipelineState> pipeline = d.fragmentFunction ? [device newRenderPipelineStateWithDescriptor:d error:&error] : nil;
      if (!pipeline) NSLog(@"[SKNewsArt] no wave: %@", error);
      dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) self = weakSelf;
        if (self) self->_pipeline = pipeline;
      });
    }];
}

- (SKNewsMotion)motion {
    return SKNewsMotionOf(UIAccessibilityIsReduceMotionEnabled(), SKLowPowerMode(), _pipeline != nil);
}

- (void)placePage:(UIView *)page picture:(NSString *)url next:(UIView *)next picture:(NSString *)nextURL progress:(CGFloat)progress {
    if (_progress == 0 || progress == 0) _turning = self.motion;
    _page = page;
    _url = [url copy];
    _next = next;
    _nextURL = [nextURL copy];
    _progress = progress;
    [self setNeedsLayout];
}

- (void)setImage:(UIImage *)image forURL:(NSString *)url {
    if (!image) return;
    _pictures[url] = image;
    if (_progress == 0 && [url isEqualToString:_url]) {
        _before.alpha = 0;
        [UIView animateWithDuration:0.3 animations:^{ self->_before.alpha = 1; }];
    }
    [self setNeedsLayout];
}

- (void)purge {
    [_pictures removeAllObjects];
    [_textures removeAllObjects];
    [self setNeedsLayout];
}

#pragma mark - Drawing

/// Once a frame, however often the strip moved.
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGSize size = self.bounds.size;
    CGFloat scale = self.traitCollection.displayScale ?: 1;
    CGSize pixels = CGSizeMake(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
    if (_metal && !CGSizeEqualToSize(_metal.drawableSize, pixels)) {
        _metal.contentsScale = scale;
        _metal.drawableSize = pixels;
        [_texts removeAllObjects];
    }
    _metal.frame = self.bounds;

    BOOL waves = _progress > 0 && _turning == SKNewsMotionWave;
    if (waves ? [self drawWave] : YES) {
        _metal.hidden = !waves;
        self.strip.hidden = _before.hidden = _after.hidden = waves;
    }
    if (!waves) {
        _before.image = _url ? _pictures[_url] : nil;
        _after.image = _progress > 0 && _nextURL ? _pictures[_nextURL] : nil;
        _before.frame = CGRectMake(-_progress * size.width, 0, size.width, size.height);
        _after.frame = CGRectMake((1 - _progress) * size.width, 0, size.width, size.height);
        [_texts removeAllObjects];
    }
    [CATransaction commit];
}

- (BOOL)drawWave {
    id<CAMetalDrawable> drawable = [_metal nextDrawable];
    if (!drawable) return NO;
    id<MTLTexture> before = [self pictureAt:_url], after = [self pictureAt:_nextURL];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    SKWaveUniforms u = {
        .size = {drawable.texture.width, drawable.texture.height},
        .beforeSize = {before.width, before.height},
        .afterSize = {after.width, after.height},
        .progress = _progress,
    };
    id<MTLCommandBuffer> commands = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [commands renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:_pipeline];
    [encoder setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [encoder setFragmentTexture:before atIndex:0];
    [encoder setFragmentTexture:after atIndex:1];
    [encoder setFragmentTexture:[self textOf:_page] atIndex:2];
    [encoder setFragmentTexture:[self textOf:_next] atIndex:3];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [commands commit];
    [commands waitUntilScheduled];
    [drawable present];
    return YES;
}

- (id<MTLTexture>)pictureAt:(NSString *)url {
    CGImageRef image = url ? _pictures[url].CGImage : NULL;
    if (!image) return _none;
    id<MTLTexture> texture = _textures[url];
    if (!texture) {
        size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
        texture = [self textureOfWidth:width height:height drawing:^(CGContextRef context) {
          CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
        }];
        _textures[url] = texture;
    }
    return texture ?: _none;
}

- (id<MTLTexture>)textOf:(UIView *)page {
    if (!page) return _none;
    id<MTLTexture> texture = [_texts objectForKey:page];
    if (!texture) {
        CGSize pixels = _metal.drawableSize;
        CGFloat scale = _metal.contentsScale;
        texture = [self textureOfWidth:pixels.width height:pixels.height drawing:^(CGContextRef context) {
          CGContextTranslateCTM(context, 0, pixels.height);
          CGContextScaleCTM(context, scale, -scale);
          [page.layer renderInContext:context];
        }];
        if (texture) [_texts setObject:texture forKey:page];
    }
    return texture ?: _none;
}

/// Clear where nothing is drawn.
- (id<MTLTexture>)textureOfWidth:(size_t)width height:(size_t)height drawing:(void (^)(CGContextRef context))drawing {
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, srgb,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(srgb);
    if (!context) return nil;
    if (drawing) drawing(context);
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                 width:width
                                                                                height:height
                                                                             mipmapped:NO];
    id<MTLTexture> texture = [_device newTextureWithDescriptor:d];
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height)
               mipmapLevel:0
                 withBytes:CGBitmapContextGetData(context)
               bytesPerRow:CGBitmapContextGetBytesPerRow(context)];
    CGContextRelease(context);
    return texture;
}

@end
