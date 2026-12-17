#import <UIKit/UIKit.h>

/// Falling snow behind a screen's UI. Flakes follow the device's gravity (tilt the phone and the snow slides with it),
/// wrap round the edges, and run only between -resume and -pause while on screen, the app is active and Reduce Motion is
/// off. One CALayer per flake, moved by a display link: no per-frame drawing or allocation.
@class SKSnowView;
/// Told after each step, so a frosted card can draw soft copies of the flakes under it.
@protocol SKSnowListener <NSObject>
- (void)snowDidStep:(SKSnowView *)snow;
@end

@interface SKSnowView : UIView
/// The snow of the screen that resumed last: new frosted cards listen to it.
+ (SKSnowView *)current;
- (void)resume;
- (void)pause;
- (void)addListener:(id<SKSnowListener>)listener;
- (NSInteger)flakeCount;
- (CGPoint)flakePosition:(NSInteger)i;
- (CGFloat)flakeDiameter:(NSInteger)i;
@end
