#import "SKEventMusic.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import "SKEventTheme.h"

static NSString *const kVolume = @"event_music_volume";
static const NSTimeInterval kFadeIn = 2.5, kFadeOut = 1.5;

static AVAudioPlayer *sPlayer;
static BOOL sEnding;
static NSInteger sGeneration;

@implementation SKEventMusic

+ (void)initialize {
    if (self != SKEventMusic.class) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) { [sPlayer pause]; }];
    // Also after a phone call, which pauses the player without the app leaving the screen.
    [center addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
                      if (sPlayer && !sEnding && !sPlayer.playing) [self fadeIn:0.7];
                    }];
}

+ (NSInteger)volume {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:kVolume];
    return stored ? [stored integerValue] : 50;
}

+ (void)setVolume:(NSInteger)percent {
    [NSUserDefaults.standardUserDefaults setInteger:percent forKey:kVolume];
    if (sPlayer && !sEnding && percent > 0) [sPlayer setVolume:[self gain] fadeDuration:0.2];
    else [self sync];
}

/// Loudness is heard roughly as the square of the amplitude's percentage.
+ (float)gain {
    float part = [self volume] / 100.0f;
    return part * part;
}

+ (void)sync {
    if (![SKEventTheme animating] || [self volume] == 0) {
        [self stop];
        return;
    }
    if (sPlayer && !sEnding) return;
    // Never over the player's own music.
    if (!sPlayer && AVAudioSession.sharedInstance.otherAudioPlaying) return;
    NSString *asset = [SKEventTheme musicName];
    [sPlayer stop];
    sPlayer = nil;
    sEnding = NO;
    NSInteger generation = ++sGeneration;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
      NSError *error = nil;
      AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:[[NSDataAsset alloc] initWithName:asset].data error:&error];
      player.numberOfLoops = -1;
      player.volume = 0;
      [player prepareToPlay];
      dispatch_async(dispatch_get_main_queue(), ^{
        if (!player) NSLog(@"[music] cannot play %@: %@", asset, error);
        if (!player || generation != sGeneration) return;
        // The launcher keeps quiet on a muted phone; the game's own category returns with stop.
        [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategorySoloAmbient error:nil];
        sPlayer = player;
        [self fadeIn:kFadeIn];
      });
    });
}

+ (void)fadeIn:(NSTimeInterval)seconds {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    [sPlayer play];
    [sPlayer setVolume:[self gain] fadeDuration:seconds];
}

+ (void)stop {
    if (sEnding) return;
    NSInteger generation = ++sGeneration;
    if (!sPlayer) return;
    sEnding = YES;
    [sPlayer setVolume:0 fadeDuration:kFadeOut];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kFadeOut * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (generation != sGeneration) return;
      [sPlayer stop];
      sPlayer = nil;
      sEnding = NO;
      [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    });
}

@end
