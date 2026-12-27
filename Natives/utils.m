#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dirent.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <os/proc.h>
#import <signal.h>
#import <stdatomic.h>
#import <sys/mman.h>
#import <sys/sysctl.h>
#import <sys/ucontext.h>
#import <unistd.h>

#include "utils.h"

BOOL isJailbroken = NO;

#define CS_OPS_STATUS 0
#define CS_DEBUGGED 0x10000000
int csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize);

// SecTask is in Security.framework but not the public headers; as Amethyst-iOS.
typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

static NSMutableDictionary *_entitlements = nil;

// iOS 26 TXM JIT detection, ported from AngelAuraMC / Amethyst-iOS: the process cannot create executable pages itself
// (W^X in hardware on A17+/M-series), so JIT needs a debugger (StikJIT) running a script that services the VM's brk
// codegen syscalls (assets/skapsule-jit.js).

// Can this process turn writable memory into executable memory on its own?
static BOOL DeviceCanCreateRXMap(void) {
    uint32_t *map = mmap(NULL, getpagesize(), PROT_READ | PROT_WRITE, MAP_ANONYMOUS | MAP_SHARED, -1, 0);
    if (map == MAP_FAILED) {
        return NO;
    }
    *map = 0xFFFFFFFF;
    int ret = mprotect(map, getpagesize(), PROT_READ | PROT_EXEC);
    munmap(map, getpagesize());
    return ret == 0;
}

// Deterministically detect a Trusted Execution Monitor by looking for its
// firmware image under /private/preboot; fall back to chip-ID heuristics.
static BOOL DeviceHasTXMReal(void) {
    DIR *d = opendir("/private/preboot");
    if (!d) {
        int64_t (*MGGetSInt64Answer)(NSString *, int64_t) = dlsym(RTLD_DEFAULT, "MGGetSInt64Answer");
        if (!MGGetSInt64Answer) {
            if (@available(iOS 19.0, *)) return YES;
            return NO;
        }
        NSUInteger chipID = (NSUInteger)MGGetSInt64Answer(@"ChipID", 0);
        switch (chipID) {
            case 0x8020:  // A12
            case 0x8027:  // A12X/Z
                return NO;
            case 0x8030:  // A13
            case 0x8101:  // A14
            case 0x8103:  // M1
                if (@available(iOS 27.0, *)) return YES;
                return NO;
            default:
                if (@available(iOS 19.0, *)) return YES;
                return NO;
        }
    }
    struct dirent *dir;
    char txmPath[PATH_MAX] = {0};
    while ((dir = readdir(d)) != NULL) {
        if (strlen(dir->d_name) == 96) {
            snprintf(txmPath, sizeof(txmPath),
                     "/private/preboot/%s/usr/standalone/firmware/FUD/Ap,TrustedExecutionMonitor.img4", dir->d_name);
            break;
        }
    }
    closedir(d);
    return txmPath[0] != '\0' && access(txmPath, F_OK) == 0;
}

JITFlags DeviceGetJITFlags(void) {
    static JITFlags cachedFlags = 0;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      const char *override = getenv("JIT_FLAGS");
      if (override) {
          cachedFlags = (JITFlags)strtoul(override, NULL, 0);
          NSLog(@"[JIT] Using overridden JIT flags: 0x%X", cachedFlags);
          return;
      }
      cachedFlags = 0;
#if TARGET_OS_SIMULATOR
      // A simulator process is a macOS process: the kernel grants executable memory, there is no
      // TXM, and nothing needs mirrored mapping. The runtime's iOS version must not imply otherwise.
      NSLog(@"[JIT] Simulator: no TXM, plain executable mappings");
      return;
#endif
      if (@available(iOS 26.0, *)) {
          cachedFlags |= JIT_FLAG_IS_IOS_26;
          if (!DeviceCanCreateRXMap()) {
              cachedFlags |= JIT_FLAG_FORCE_MIRRORED;
          }
      }
      if (DeviceHasTXMReal()) {
          cachedFlags |= JIT_FLAG_HAS_TXM;
      }
      NSLog(@"[JIT] Computed JIT flags: 0x%X", cachedFlags);
    });
    return cachedFlags;
}

BOOL DeviceHasJITFlags(JITFlags flags) { return (DeviceGetJITFlags() & flags) == flags; }

// Exported (default visibility) so the AngelAuraMC libjvm can dlsym this to
// decide whether to use its TXM/mirror-mapped codegen path.
__attribute__((visibility("default"))) BOOL DeviceHasTXM(void) { return DeviceHasJITFlags(JIT_FLAG_HAS_TXM); }

BOOL JIT26IsLikelyDebuggerKeepAttached(void) {
    // getppid() is launchd (1) unless a debugger (StikDebug) is actively attached.
    return getppid() != 1;
}

NSURL *skJITEnableURL(void) {
    NSURLComponents *url = [NSURLComponents componentsWithString:@"stikjit://enable-jit"];
    NSMutableArray<NSURLQueryItem *> *query =
        [NSMutableArray arrayWithObjects:[NSURLQueryItem queryItemWithName:@"bundle-id"
                                                                     value:NSBundle.mainBundle.bundleIdentifier ?: @""],
                                         [NSURLQueryItem queryItemWithName:@"pid" value:@(getpid()).stringValue], nil];
    // StikDebug runs an inline script, so none needs importing or assigning; builds before script-data ignore it and
    // use the script assigned to the bundle id. Without a TXM an attached debugger suffices and StikJIT's guide says to
    // send no script.
    NSString *scriptPath = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"skapsule-jit.js"];
    NSData *script = DeviceHasTXM() ? [NSData dataWithContentsOfFile:scriptPath] : nil;
    if (script) {
        // base64url, which StikDebug converts back; plain base64's '+' would arrive as a space.
        NSString *encoded = [[[[script base64EncodedStringWithOptions:0] stringByReplacingOccurrencesOfString:@"+"
                                                                                                   withString:@"-"]
            stringByReplacingOccurrencesOfString:@"/"
                                      withString:@"_"] stringByReplacingOccurrencesOfString:@"=" withString:@""];
        [query addObject:[NSURLQueryItem queryItemWithName:@"script-data" value:encoded]];
    }
    url.queryItems = query;
    return url.URL;
}

NSString *skStageJITScriptToDocuments(void) {
    NSString *src = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"skapsule-jit.js"];
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!docs) {
        return nil;
    }
    NSString *dst = [docs stringByAppendingPathComponent:@"skapsule-jit.js"];
    // The script used to ship as UniversalJIT26.js; drop the stale copy so Files does not
    // offer two scripts to import, only one of which we keep up to date.
    [NSFileManager.defaultManager removeItemAtPath:[docs stringByAppendingPathComponent:@"UniversalJIT26.js"]
                                             error:nil];
    NSData *data = [NSData dataWithContentsOfFile:src];
    if (!data) {
        NSLog(@"[JIT] Bundled skapsule-jit.js missing; cannot stage to Documents");
        return nil;
    }
    [data writeToFile:dst atomically:YES];  // overwrite each launch so updates propagate
    NSLog(@"[JIT] Staged JIT script for StikJIT import: %@", dst);
    return dst;
}

static atomic_int skJITTrapsUnanswered;

static void skJITTrapHandler(int sig, siginfo_t *info, void *context) {
    static const uint32_t kBrk0x69 = 0xD4200D20;  // brk #0x69, BreakGetJITMapping in libjvm
    ucontext_t *uc = context;
    uint64_t pc = uc->uc_mcontext->__ss.__pc;
    if ((pc & 3) == 0 && *(const uint32_t *)(uintptr_t)pc == kBrk0x69) {
        // The registers stay as they are, so returning asks again: a debugger with the script may be there by then.
        // Never skip it: the VM's own mapping then succeeds without being executable, and its first stub is a SIGBUS.
        static const char msg[] = "[JIT26] brk #0x69 was not serviced by a debugger; asking again every second\n";
        if (atomic_fetch_add(&skJITTrapsUnanswered, 1) == 0) write(STDERR_FILENO, msg, sizeof(msg) - 1);
        usleep(1000 * 1000);
        return;
    }
    // Not ours: put the default back so the instruction traps again and crashes with a report.
    signal(sig, SIG_DFL);
}

void skInstallJITTrapGuard(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_flags = SA_SIGINFO;
    sa.sa_sigaction = skJITTrapHandler;
    sigaction(SIGTRAP, &sa, NULL);
}

int skJITTrapsUnansweredCount(void) { return atomic_load(&skJITTrapsUnanswered); }

BOOL skDebuggerAttached(void) {
    uint32_t flags = 0;
    csops(getpid(), CS_OPS_STATUS, &flags, sizeof(flags));
    return (flags & CS_DEBUGGED) != 0;
}

BOOL isJITEnabled(BOOL checkCSFlags) {
    (void)checkCSFlags;
#if TARGET_OS_SIMULATOR
    return YES;  // no debugger is needed or possible; see DeviceGetJITFlags
#endif
    uint32_t flags = 0;
    csops(getpid(), CS_OPS_STATUS, &flags, sizeof(flags));
    if ((flags & CS_DEBUGGED) == 0) {
        return NO;
    }
    // Pre-iOS-26 / non-TXM: an attached debugger (CS_DEBUGGED) is sufficient.
    if (!DeviceHasJITFlags(JIT_FLAG_FORCE_MIRRORED | JIT_FLAG_HAS_TXM)) {
        return YES;
    }
    // iOS 26 TXM: JIT works only while the debugger running the JIT script stays
    // attached to service the VM's brk-based codegen syscalls.
    return JIT26IsLikelyDebuggerKeepAttached();
}

id getEntitlementValue(NSString *key) {
    // Once a lookup into a never-populated dictionary: it always returned nil, silently disabling the TrollStore
    // PT_TRACE_ME JIT path (main.m) and pinning -XX:-UseCompressedClassPointers on (JavaLauncher.m).
    if (!key) return nil;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ _entitlements = [NSMutableDictionary dictionary]; });

    @synchronized(_entitlements) {
        id cached = _entitlements[key];
        if (cached) return (cached == NSNull.null) ? nil : cached;

        id value = nil;
        SecTaskRef task = SecTaskCreateFromSelf(NULL);
        if (task) {
            CFTypeRef raw = SecTaskCopyValueForEntitlement(task, (__bridge CFStringRef)key, NULL);
            if (raw) {
                value = CFBridgingRelease(raw);
            }
            CFRelease(task);
        }
        // Negative results are cached too: an unsigned/unentitled build would otherwise
        // pay for the lookup on every call.
        _entitlements[key] = value ?: NSNull.null;
        return value;
    }
}

void skExcludeFromBackup(NSString *path) {
    [[NSURL fileURLWithPath:path] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
}

// --- Java heap cap ------------------------------------------------------------

static NSString *const kMaxRamKey = @"max_ram_mb";

int sk_ram_max_mb(void) {
    int half = (int)((NSProcessInfo.processInfo.physicalMemory >> 20) / 2);
    int stepped = half / SK_RAM_STEP_MB * SK_RAM_STEP_MB;
    if (stepped < SK_RAM_MIN_MB) return SK_RAM_MIN_MB;
    if (stepped > 4096) return 4096;
    return stepped;
}

int sk_ram_available_mb(void) {
    // os_proc_available_memory is what actually bounds us: the app's remaining jetsam
    // allowance, not the device's free page count.
    size_t available = os_proc_available_memory();
    if (available > 0) return (int)(available >> 20);
    return (int)(NSProcessInfo.processInfo.physicalMemory >> 20);
}

int sk_ram_total_mb(void) { return (int)(NSProcessInfo.processInfo.physicalMemory >> 20); }

int sk_ram_get_mb(void) {
    id val = [NSUserDefaults.standardUserDefaults objectForKey:kMaxRamKey];
    int mb = val ? [val intValue] : SK_RAM_DEFAULT_MB;
    int max = sk_ram_max_mb();
    if (mb < SK_RAM_MIN_MB) mb = SK_RAM_MIN_MB;
    if (mb > max) mb = max;
    // The heap is only part of the footprint: leave room for the code cache, GL, audio and UIKit inside the jetsam
    // allowance.
    size_t available = os_proc_available_memory();
    if (available > 0) {
        int room = (int)(available >> 20) - SK_RAM_NATIVE_RESERVE_MB;
        room = room / SK_RAM_STEP_MB * SK_RAM_STEP_MB;
        if (mb > room) mb = room < SK_RAM_MIN_MB ? SK_RAM_MIN_MB : room;
    }
    return mb;
}

void sk_ram_set_mb(int mb) {
    int max = sk_ram_max_mb();
    if (mb < SK_RAM_MIN_MB) mb = SK_RAM_MIN_MB;
    if (mb > max) mb = max;
    [NSUserDefaults.standardUserDefaults setInteger:mb forKey:kMaxRamKey];
}

UIFont *SKTitleFont(CGFloat size) {
    static CTFontDescriptorRef descriptor;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      NSData *data = [[NSDataAsset alloc] initWithName:@"TitleFont"].data;
      if (data) descriptor = CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data);
    });
    if (!descriptor) return [UIFont boldSystemFontOfSize:size];
    return (__bridge_transfer UIFont *)CTFontCreateWithFontDescriptor(descriptor, size, NULL);
}

UIEdgeInsets SKGameSafeAreaInsets(UIView *view) {
    // The display curve clips only the corners, so the long edges inset far less: 8pt sides, 2pt top and bottom keep
    // corners off the HUD.
    static const CGFloat kSideAllowance = 8.0f;
    static const CGFloat kEndAllowance = 2.0f;

    // UIKit's sensor-housing inset adds ~11pt of margin (Island: ends ~48pt, safe area 59pt) that shows as a gap; give
    // it back, clamped.
    static const CGFloat kHousingMargin = 11.0f;

    UIEdgeInsets insets = UIEdgeInsetsZero;
    insets = view.safeAreaInsets;

    UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
    orientation = view.window.windowScene.interfaceOrientation;

    // UIInterfaceOrientation inverts its name: LandscapeRight == UIDeviceOrientationLandscapeLeft == home-button edge
    // right, so the sensor housing is on the LEFT (confirmed on device). Backwards paints the game under the Dynamic
    // Island.
    CGFloat housing = MAX(MAX(insets.left, insets.right) - kHousingMargin, 0.0f);
    CGFloat left = kSideAllowance, right = kSideAllowance;
    if (orientation == UIInterfaceOrientationLandscapeRight) {
        left = housing;
    } else if (orientation == UIInterfaceOrientationLandscapeLeft) {
        right = housing;
    } else {
        // Orientation not known yet (first layout pass): keep both sides clear rather than
        // guessing wrong and painting under the island.
        left = right = housing;
    }

    return UIEdgeInsetsMake(MAX(insets.top, kEndAllowance), left, kEndAllowance, right);
}
