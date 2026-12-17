#import "AppDelegate.h"
#import <AVFoundation/AVFoundation.h>
#import "SceneDelegate.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // The default category follows the silent switch, which mutes the whole game.
    AVAudioSession *session = AVAudioSession.sharedInstance;
    [session setCategory:AVAudioSessionCategoryPlayback error:nil];
    [session setActive:YES error:nil];
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioSessionInterruptionNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
                                                  if ([note.userInfo[AVAudioSessionInterruptionTypeKey]
                                                          unsignedIntegerValue] == AVAudioSessionInterruptionTypeEnded)
                                                      [AVAudioSession.sharedInstance setActive:YES error:nil];
                                                }];
    return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                                   options:(UISceneConnectionOptions *)options {
    return [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
}

- (void)application:(UIApplication *)application didDiscardSceneSessions:(NSSet<UISceneSession *> *)sceneSessions {
}

- (void)applicationWillTerminate:(UIApplication *)application {
}

@end
