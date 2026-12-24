#import "SKEventTheme.h"
#import "SKGfxSettings.h"
#import "SKEventMusic.h"
#import "SKNewsFeed.h"
#import "SKSnowView.h"

static NSString *const kKind = @"event_theme_kind";
static NSString *const kStart = @"event_theme_start";
static NSString *const kEnd = @"event_theme_end";
static NSString *const kEnabled = @"event_effects";
static NSString *const kWinterfest = @"winterfest";

static const NSInteger kGlassTag = 0x474C4153;
static const NSInteger kCapTag = 0x434150;

/// Settled snow on a rounded view's top edge: a white line along the top, fading away down the corners.
@interface SKSnowCapView : UIView
@end

@implementation SKSnowCapView
+ (Class)layerClass {
    return CAShapeLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.tag = kCapTag;
    self.userInteractionEnabled = NO;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    CAShapeLayer *line = (CAShapeLayer *)self.layer;
    line.fillColor = nil;
    line.strokeColor = [UIColor colorWithWhite:1 alpha:0.95].CGColor;
    line.lineWidth = 2.2;
    CAGradientLayer *fade = [CAGradientLayer layer];
    fade.colors = @[(id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor];
    fade.startPoint = CGPointMake(0.5, 0);
    line.mask = fade;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    if (bounds.size.height <= 0) return;
    CGFloat corner = 0;
    for (UIView *up = self.superview; up && corner == 0 && up != self.window; up = up.superview) {
        corner = up.layer.cornerRadius;
        if ([up isKindOfClass:UIVisualEffectView.class] || up.tag == kGlassTag) break;
    }
    CGFloat radius = MIN(corner > 0 ? corner : bounds.size.height / 2, bounds.size.height / 2);
    ((CAShapeLayer *)self.layer).path =
        [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 1.1, 1.1) cornerRadius:MAX(radius - 1.1, 0)].CGPath;
    CAGradientLayer *fade = (CAGradientLayer *)self.layer.mask;
    fade.frame = bounds;
    fade.endPoint = CGPointMake(0.5, MIN(1, (radius + 2) / bounds.size.height));
}
@end

/// The frosted card's blur, with soft enlarged copies of the flakes under the card drawn on it, since a blur alone
/// would swallow the small flakes.
@interface SKGlassView : UIVisualEffectView <SKSnowListener>
@property (nonatomic, strong) NSArray<CALayer *> *dots;
@end

@implementation SKGlassView

+ (UIImage *)softDot {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGFloat size = 32;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)];
        image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGFloat parts[] = {1, 1, 1, 0.75, 1, 1, 1, 0};
            CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
            CGContextDrawRadialGradient(ctx.CGContext, gradient, CGPointMake(size / 2, size / 2), 0, CGPointMake(size / 2, size / 2), size / 2, 0);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
        }];
    });
    return image;
}

- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if (!(self = [super initWithEffect:effect])) return nil;
    NSMutableArray *dots = [NSMutableArray array];
    for (int i = 0; i < 24; i++) {
        CALayer *dot = [CALayer layer];
        dot.contents = (__bridge id)[SKGlassView softDot].CGImage;
        dot.hidden = YES;
        dot.actions = @{@"position": NSNull.null, @"hidden": NSNull.null, @"bounds": NSNull.null};
        [self.contentView.layer addSublayer:dot];
        [dots addObject:dot];
    }
    self.dots = dots;
    SKSnowCapView *cap = [[SKSnowCapView alloc] initWithFrame:CGRectZero];
    [self.contentView addSubview:cap];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat radius = self.superview.layer.cornerRadius;
    self.layer.cornerRadius = radius > 0 ? radius : self.bounds.size.height / 2;
    // A button builds its title and image views lazily, above anything added before them: keep the blur behind.
    if (self.superview.subviews.firstObject != self) [self.superview sendSubviewToBack:self];
    UIView *cap = [self.contentView viewWithTag:kCapTag];
    cap.frame = self.bounds;
    [cap setNeedsLayout];
    cap.hidden = ![[SKEventTheme activeKind] isEqualToString:@"winterfest"];
}

- (void)snowDidStep:(SKSnowView *)snow {
    if (!self.window || self.hidden || self.bounds.size.width == 0) return;
    CGRect area = [snow convertRect:self.bounds fromView:self];
    NSInteger used = 0;
    NSInteger count = [snow flakeCount];
    for (NSInteger i = 0; i < count && used < (NSInteger)self.dots.count; i++) {
        CGPoint p = [snow flakePosition:i];
        CGFloat r = [snow flakeDiameter:i] * 2;
        if (p.x < CGRectGetMinX(area) - r || p.x > CGRectGetMaxX(area) + r || p.y < CGRectGetMinY(area) - r ||
            p.y > CGRectGetMaxY(area) + r)
            continue;
        CALayer *dot = self.dots[used++];
        dot.bounds = CGRectMake(0, 0, r * 2, r * 2);
        dot.position = CGPointMake(p.x - area.origin.x, p.y - area.origin.y);
        dot.hidden = NO;
    }
    for (; used < (NSInteger)self.dots.count; used++) self.dots[used].hidden = YES;
}
@end

@implementation SKEventTheme

+ (BOOL)enabled {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:kEnabled];
    return value == nil ? YES : [value boolValue];
}

+ (void)setEnabled:(BOOL)on {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:kEnabled];
}

+ (void)updateWithNews:(NSArray<SKNewsItem *> *)items {
    if (items.count == 0) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (SKNewsItem *item in items) {
        if ([item.title rangeOfString:kWinterfest options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
        if (item.endsAt != 0 && item.endsAt <= now) continue;
        [defaults setObject:kWinterfest forKey:kKind];
        [defaults setDouble:item.startsAt forKey:kStart];
        [defaults setDouble:item.endsAt == 0 ? now + 86400 : item.endsAt forKey:kEnd];
        return;
    }
    [defaults removeObjectForKey:kKind];
}

+ (NSString *)activeKind {
    if (![self enabled]) return nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![[defaults stringForKey:kKind] isEqualToString:kWinterfest]) return nil;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    return now >= [defaults doubleForKey:kStart] && now < [defaults doubleForKey:kEnd] ? kWinterfest : nil;
}

+ (NSString *)bootBackgroundName {
    return [[self activeKind] isEqualToString:kWinterfest] ? @"BootBackgroundWinterfest" : @"BootBackground";
}

+ (NSString *)musicName {
    return [[self activeKind] isEqualToString:kWinterfest] ? @"EventMusicWinterfest" : nil;
}

+ (BOOL)animating {
    return [self activeKind] != nil && !SKLowPowerMode() && !UIAccessibilityIsReduceMotionEnabled();
}

+ (SKSnowView *)snowOnHost:(UIView *)host {
    for (UIView *v in host.subviews)
        if ([v isKindOfClass:SKSnowView.class]) return (SKSnowView *)v;
    return nil;
}

+ (BOOL)syncOnHost:(UIView *)host {
    BOOL on = [self animating];
    SKSnowView *snow = [self snowOnHost:host];
    if (on && !snow) {
        snow = [[SKSnowView alloc] initWithFrame:host.bounds];
        // Index 0 is the ground picture (SKInstallGround); the snow goes right above it.
        [host insertSubview:snow atIndex:MIN(1, host.subviews.count)];
    } else if (!on && snow) {
        [snow pause];
        [snow removeFromSuperview];
        snow = nil;
    }
    [snow resume];
    [SKEventMusic sync];
    return on;
}

+ (void)pauseOnHost:(UIView *)host {
    [[self snowOnHost:host] pause];
}

+ (void)setGlass:(BOOL)glass onCard:(UIView *)card restoreColor:(UIColor *)color {
    SKGlassView *blur = (SKGlassView *)[card viewWithTag:kGlassTag];
    if (glass) {
        card.backgroundColor = UIColor.clearColor;
        if (!blur) {
            blur = [[SKGlassView alloc]
                initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
            blur.tag = kGlassTag;
            blur.userInteractionEnabled = NO;
            blur.frame = card.bounds;
            blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            blur.clipsToBounds = YES;
            blur.contentView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
            [card insertSubview:blur atIndex:0];
        }
        [card sendSubviewToBack:blur];
        [[SKSnowView current] addListener:blur];
    } else {
        [blur removeFromSuperview];
        card.backgroundColor = color;
    }
}

+ (void)setSnowCap:(BOOL)cap onView:(UIView *)view {
    UIView *line = [view viewWithTag:kCapTag];
    if (!cap || ![[self activeKind] isEqualToString:kWinterfest]) {
        [line removeFromSuperview];
        return;
    }
    if (!line) {
        line = [[SKSnowCapView alloc] initWithFrame:view.bounds];
        [view addSubview:line];
    }
    [view bringSubviewToFront:line];
}

@end
