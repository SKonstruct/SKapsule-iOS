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

/// Asks the helper to @"prepare" (check LocalDevVPN, mount the Developer Disk Image) or
/// @"reset" (drop its cached disk image). Completion runs on the main queue.
+ (void)perform:(NSString *)operation completion:(void (^)(BOOL ok, NSString *message))completion;

/// Whatever the selected method is (the JIT Setup sheet's Enable page); `failure` runs on the main queue.
+ (void)enableBuiltInWithFailure:(void (^)(NSString *message))failure;

/// Success means the request started; readiness arrives through isJITEnabled(). `failure` runs on the main queue.
+ (void)requestJITWithFailure:(void (^)(NSString *message))failure;

@end

NS_ASSUME_NONNULL_END
