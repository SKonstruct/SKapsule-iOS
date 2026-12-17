#import "SKSnowView.h"
#import <CoreMotion/CoreMotion.h>

enum { SKSnowCount = 90, SKSnowBuckets = 3 };

@interface SKSnowView () {
    CGFloat _x[SKSnowCount], _y[SKSnowCount], _vx[SKSnowCount], _vy[SKSnowCount], _speed[SKSnowCount], _phase[SKSnowCount];
    CGFloat _gx, _gy, _clock;
    CFTimeInterval _last;
}
@property (nonatomic, strong) NSArray<CALayer *> *flakes;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic) BOOL wanted;
@property (nonatomic) BOOL placed;
@property (nonatomic) CGSize laidOut;
@property (nonatomic, strong) NSHashTable<id<SKSnowListener>> *listeners;
@end

@implementation SKSnowView

static __weak SKSnowView *sCurrent;

+ (SKSnowView *)current {
    return sCurrent;
}

- (void)addListener:(id<SKSnowListener>)listener {
    if (!self.listeners) self.listeners = [NSHashTable weakObjectsHashTable];
    [self.listeners addObject:listener];
}

- (NSInteger)flakeCount { return SKSnowCount; }
- (CGPoint)flakePosition:(NSInteger)i { return CGPointMake(_x[i], _y[i]); }
- (CGFloat)flakeDiameter:(NSInteger)i { return self.flakes[i].bounds.size.width; }

+ (CMMotionManager *)motion {
    static CMMotionManager *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ manager = [[CMMotionManager alloc] init]; });
    return manager;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _gy = 1;
    CGFloat scale = UIScreen.mainScreen.scale;
    NSMutableArray *images = [NSMutableArray array];
    CGFloat sizes[SKSnowBuckets] = {1.6, 2.7, 3.8};
    for (int b = 0; b < SKSnowBuckets; b++) {
        CGFloat d = sizes[b];
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(d, d) format:format];
        UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor colorWithWhite:1 alpha:0.43 + 0.215 * b] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, d, d)] fill];
        }];
        [images addObject:image];
    }
    NSMutableArray *flakes = [NSMutableArray array];
    for (int i = 0; i < SKSnowCount; i++) {
        int b = i % SKSnowBuckets;
        CALayer *layer = [CALayer layer];
        layer.contents = (__bridge id)((UIImage *)images[b]).CGImage;
        layer.contentsScale = scale;
        layer.bounds = CGRectMake(0, 0, sizes[b], sizes[b]);
        layer.actions = @{@"position": NSNull.null};
        [self.layer addSublayer:layer];
        [flakes addObject:layer];
        _speed[i] = (0.8 + arc4random_uniform(1000) / 2500.0) * (38 + b * 26);
        _phase[i] = arc4random_uniform(6283) / 1000.0;
    }
    self.flakes = flakes;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)resume {
    sCurrent = self;
    self.wanted = YES;
    [self refresh];
}

- (void)pause {
    self.wanted = NO;
    [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self refresh];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (self.placed && size.width > 0 && !CGSizeEqualToSize(size, self.laidOut)) {
        for (int i = 0; i < SKSnowCount; i++) {
            _x[i] *= size.width / self.laidOut.width;
            _y[i] *= size.height / self.laidOut.height;
        }
    }
    self.laidOut = size;
    if (!self.placed && self.bounds.size.width > 0) {
        self.placed = YES;
        for (int i = 0; i < SKSnowCount; i++) {
            _x[i] = arc4random_uniform((uint32_t)self.bounds.size.width);
            _y[i] = arc4random_uniform((uint32_t)self.bounds.size.height);
        }
        [self refresh];
    }
}

- (void)refresh {
    BOOL should = self.wanted && self.window && self.placed &&
                  UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                  !UIAccessibilityIsReduceMotionEnabled();
    if (should == (self.link != nil)) return;
    if (should) {
        _last = 0;
        self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        if (NSProcessInfo.processInfo.lowPowerModeEnabled) self.link.preferredFramesPerSecond = 30;
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        CMMotionManager *motion = [SKSnowView motion];
        if (motion.deviceMotionAvailable && !motion.deviceMotionActive) {
            motion.deviceMotionUpdateInterval = 1.0 / 30;
            __weak typeof(self) weakSelf = self;
            [motion startDeviceMotionUpdatesToQueue:NSOperationQueue.mainQueue
                                        withHandler:^(CMDeviceMotion *data, NSError *error) {
                                          if (data) [weakSelf gravity:data.gravity];
                                        }];
        }
    } else {
        [self.link invalidate];
        self.link = nil;
        [[SKSnowView motion] stopDeviceMotionUpdates];
    }
}

// CoreMotion's gravity points toward the ground in the device's axes (x right, y up); screen axes are x right, y down.
- (void)gravity:(CMAcceleration)g {
    CGFloat dx, dy;
    switch (self.window.windowScene.interfaceOrientation) {
        case UIInterfaceOrientationPortraitUpsideDown: dx = -g.x; dy = g.y; break;
        case UIInterfaceOrientationLandscapeLeft: dx = g.y; dy = g.x; break;
        case UIInterfaceOrientationLandscapeRight: dx = -g.y; dy = -g.x; break;
        default: dx = g.x; dy = -g.y; break;
    }
    _gx += (dx - _gx) * 0.5;
    _gy += (dy - _gy) * 0.5;
}

- (void)step:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp;
    CGFloat dt = _last == 0 ? 0 : MIN(now - _last, 0.05);
    _last = now;
    _clock += dt;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w == 0) return;

    // Lying flat leaves almost no gravity in the screen's plane; the snow then still drifts down.
    CGFloat m = hypot(_gx, _gy);
    CGFloat dirX = _gx, dirY = _gy + MAX(0, 0.3 - m);
    CGFloat sway = 14, follow = MIN(1, dt * 3);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < SKSnowCount; i++) {
        CGFloat s = _speed[i];
        _vx[i] += (dirX * s - _vx[i]) * follow;
        _vy[i] += (dirY * s - _vy[i]) * follow;
        CGFloat wobble = sin(_clock * 1.3 + _phase[i]) * sway;
        _x[i] += (_vx[i] - dirY * wobble) * dt;
        _y[i] += (_vy[i] + dirX * wobble) * dt;
        if (_x[i] < -8) _x[i] += w + 16; else if (_x[i] > w + 8) _x[i] -= w + 16;
        if (_y[i] < -8) _y[i] += h + 16; else if (_y[i] > h + 8) _y[i] -= h + 16;
        self.flakes[i].position = CGPointMake(_x[i], _y[i]);
    }
    [CATransaction commit];
    for (id<SKSnowListener> listener in self.listeners.allObjects) [listener snowDidStep:self];
}

@end
