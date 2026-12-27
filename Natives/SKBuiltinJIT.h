#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Built-in helper (StikJIT) or the StikDebug app: both end with a debugger attached running skapsule-jit.js, so
/// readiness is isJITEnabled().
@interface SKBuiltinJIT : NSObject

typedef NS_ENUM(NSInteger, SKJITMethod) {
    SKJITMethodAutomatic = 0,
    SKJITMethodBuiltin,
    SKJITMethodStikDebug,
    /// TrollStore's enable-jit, before iOS 26 (the TXM needs a debugger after that).
    SKJITMethodTrollStore,
    /// A jailbreak that marks apps as debugged (Dopamine's Allow JIT in Apps), before iOS 26.
    SKJITMethodJailbreak,
};

/// Switched to built-in when a pairing file is imported; never changed behind the user's back after a failure (the
/// error says what to fix).
@property (class, nonatomic) SKJITMethod method;

@property (class, nonatomic, readonly) SKJITMethod resolvedMethod;

@property (class, nonatomic, readonly) BOOL selected;

/// Before iOS 26 a debugger-touched process may make executable memory itself (all TrollStore and jailbreaks give);
/// from the TXM on only a debugger that stays and answers the VM can, so those two methods are not offered.
+ (BOOL)canGrantOwnJIT;
+ (BOOL)installedWithTrollStore;
+ (BOOL)jailbreakPresent;
/// What a jailbreak that allows JIT in apps does to every app it launches.
+ (BOOL)debuggedAtLaunch;
+ (void)noteLaunchState;

/// The VPN app that points 10.7.0.1 back at this device: LocalDevVPN where it is installed (it left the App Store in
/// 2026-12), else Clash Mi with SKapsule's profile.
typedef NS_ENUM(NSInteger, SKLoopbackVPN) {
    SKLoopbackVPNNone = 0,
    SKLoopbackVPNLocalDevVPN,
    SKLoopbackVPNClashMi,
};
@property (class, nonatomic, readonly) SKLoopbackVPN loopbackVPN;
/// Traffic to the device's debug address leaves through a VPN right now (any VPN: which one cannot be told).
@property (class, nonatomic, readonly) BOOL loopbackConnected;
+ (void)openLoopbackVPN;
/// Clash Mi's own "add profile" page, filled in with SKapsule's loopback profile.
+ (void)addClashMiProfile;

/// How the saved pairing file got here: @"onDevice", @"imported", or nil when there is none.
+ (nullable NSString *)pairingSource;

+ (BOOL)stikDebugInstalled;

/// Why built-in JIT cannot run in this install, or nil when it can.
+ (nullable NSString *)unavailableReason;

+ (BOOL)hasPairingFile;

+ (NSString *)pairingPath;

/// Returns an error message, or nil.
+ (nullable NSString *)importPairingFileFromURL:(NSURL *)url;

/// `source` is @"imported" or @"onDevice"; selects built-in JIT. Returns an error message, or nil.
+ (nullable NSString *)savePairingData:(NSData *)data source:(NSString *)source;

/// Asks the helper to @"prepare" (check the loopback VPN, mount the Developer Disk Image) or
/// @"reset" (drop its cached disk image). Completion runs on the main queue.
+ (void)perform:(NSString *)operation completion:(void (^)(BOOL ok, NSString *message))completion;

/// Whatever the selected method is (the JIT Setup sheet's Enable page); `failure` runs on the main queue.
+ (void)enableBuiltInWithFailure:(void (^)(NSString *message))failure;

/// Success means the request started; readiness arrives through isJITEnabled(). `failure` runs on the main queue.
+ (void)requestJITWithFailure:(void (^)(NSString *message))failure;

@end

NS_ASSUME_NONNULL_END
