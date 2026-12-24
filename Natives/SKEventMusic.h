#import <Foundation/Foundation.h>

/// The running event's own music, looped from the moment its effects start until the game draws its first frame.
/// Main thread only.
@interface SKEventMusic : NSObject
/// 0 to 100, 50 by default; 0 is off.
+ (NSInteger)volume;
+ (void)setVolume:(NSInteger)percent;
/// Plays or fades out, whichever SKEventTheme says now.
+ (void)sync;
/// The game has loaded, or will not: fades out.
+ (void)stop;
@end
