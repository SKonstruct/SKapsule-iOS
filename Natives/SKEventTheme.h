#import <UIKit/UIKit.h>

@class SKNewsItem;

/// Seasonal looks that follow the game's own events. A theme is on only while its event is running (the window comes from
/// the news feed and is kept in the defaults, so every screen knows without fetching) and only if the player has not
/// turned event effects off.
@interface SKEventTheme : NSObject
+ (BOOL)enabled;
+ (void)setEnabled:(BOOL)on;
/// A feed that listed events replaces the stored window; an empty one (offline) keeps the last known.
+ (void)updateWithNews:(NSArray<SKNewsItem *> *)items;
/// The running theme's id ("winterfest"), or nil when none runs or the player turned event effects off.
+ (nullable NSString *)activeKind;
/// The game's loading picture to show while the game starts: the running event's, else the default.
+ (NSString *)bootBackgroundName;
/// The running event's own track, a data asset; nil when no theme runs.
+ (nullable NSString *)musicName;
/// True while a theme is running and animating (the player's switch on, Reduce Motion and Low Power Mode off).
+ (BOOL)animating;
/// Installs or removes the animation just above the host's ground, below everything else, and starts or pauses it, and its music.
/// Returns whether it is animating, which is also when cards should be glass.
+ (BOOL)syncOnHost:(UIView *)host;
+ (void)pauseOnHost:(UIView *)host;
/// Glass swaps a card's fill for a blur of what is behind it; off restores `color`.
+ (void)setGlass:(BOOL)glass onCard:(UIView *)card restoreColor:(nullable UIColor *)color;
+ (void)setSnowCap:(BOOL)cap onView:(UIView *)view;
@end
