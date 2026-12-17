#import <UIKit/UIKit.h>

// The brand ground: the app icon's gradient, #1F1F1F at the top to #0E0E0E at the bottom, behind a screen's views.
// The host keeps the flat ground colour as its fallback. The game's own views stay black.
static inline void SKInstallGround(UIView *host) {
    host.backgroundColor = [UIColor colorWithWhite:14.0 / 255.0 alpha:1.0];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 256)];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat parts[] = {31.0 / 255.0, 31.0 / 255.0, 31.0 / 255.0, 1.0, 14.0 / 255.0, 14.0 / 255.0, 14.0 / 255.0, 1.0};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
        CGContextDrawLinearGradient(ctx.CGContext, gradient, CGPointZero, CGPointMake(0, 256), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    }];
    UIImageView *ground = [[UIImageView alloc] initWithImage:image];
    ground.frame = host.bounds;
    ground.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    ground.userInteractionEnabled = NO;
    [host insertSubview:ground atIndex:0];
}
