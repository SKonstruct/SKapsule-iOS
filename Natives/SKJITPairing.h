#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Self-pairing for built-in JIT with no computer (iOS 27+): publishes a `_remotepairing-pairable-host._tcp` service
/// that iOS lists under Settings > Privacy & Security > Developer Mode, exposes the PIN it asks for, and stores the
/// pairing file built-in JIT reads (libskrppairing.a, Natives/RPPairing, runs the pairing). The user pairs from
/// Settings, so the app keeps running in the background: a continued-processing task where iOS grants one, else only
/// the short grace period. State is read through the class methods and announced with SKJITPairingDidChange on the main
/// queue.
typedef NS_ENUM(NSInteger, SKJITPairingPhase) {
    SKJITPairingPhaseIdle = 0,
    SKJITPairingPhaseWaiting,
    SKJITPairingPhasePin,
    SKJITPairingPhasePaired,
    SKJITPairingPhaseFailed,
};

extern NSNotificationName const SKJITPairingDidChange;

@interface SKJITPairing : NSObject

+ (BOOL)supported;
+ (SKJITPairingPhase)phase;
+ (nullable NSString *)pin;
+ (nullable NSString *)deviceName;
+ (nullable NSString *)failure;
+ (BOOL)backgroundLimited;

+ (void)start;
+ (void)cancel;
+ (void)reset;

@end

NS_ASSUME_NONNULL_END
