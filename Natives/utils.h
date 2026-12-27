#pragma once

#include <Foundation/Foundation.h>
#include <UIKit/UIKit.h>

extern BOOL isJailbroken;

/// Hand-rolled: `safeAreaInsets` mirrors the sensor-housing inset onto both sides and adds its own margin (wasted space
/// beside the island).
UIEdgeInsets SKGameSafeAreaInsets(UIView *view);

/// Unbounded, the titles' typeface. Wider than the system font: about 0.8 of its size takes the same room.
UIFont *SKTitleFont(CGFloat size);

BOOL isJITEnabled(BOOL checkCSFlags);
BOOL skDebuggerAttached(void);
id getEntitlementValue(NSString *key);

void skExcludeFromBackup(NSString *path);

typedef enum {
    JIT_FLAG_IS_IOS_26 = 1 << 0,
    JIT_FLAG_FORCE_MIRRORED = 1 << 1,  // process can't self-create RX pages (TXM/W^X)
    JIT_FLAG_HAS_TXM = 1 << 2,         // device has a Trusted Execution Monitor
} JITFlags;
JITFlags DeviceGetJITFlags(void);
BOOL DeviceHasJITFlags(JITFlags flags);
// Exported so the AngelAuraMC libjvm can dlsym it to pick its codegen strategy.
BOOL DeviceHasTXM(void);
BOOL JIT26IsLikelyDebuggerKeepAttached(void);
/// SIGTRAP handler for the JVM's `brk #0x69` JIT request. A servicing debugger's Mach exception port takes the trap
/// first; without one the kernel would kill the process silently, so hold the JVM's thread and ask again every second
/// until one answers. Other traps keep their default.
void skInstallJITTrapGuard(void);
/// Grows while the JVM waits for its JIT memory.
int skJITTrapsUnansweredCount(void);
NSURL *skJITEnableURL(void);
NSString *skStageJITScriptToDocuments(void);

/// SK's live set peaks near 300MB, so the JVM's ergonomics over-commit; KnightLauncher ships 512M, the default here is
/// 1024M. Only the cap (the heap starts at 128M), stepped in 128MB, at most half of physical RAM so the heap cannot
/// crowd the JIT mapping and textures into a jetsam kill.
#define SK_RAM_MIN_MB 512
#define SK_RAM_STEP_MB 128
#define SK_RAM_DEFAULT_MB 1024
#define SK_RAM_NATIVE_RESERVE_MB 512

int sk_ram_max_mb(void);
int sk_ram_available_mb(void);
int sk_ram_total_mb(void);
int sk_ram_get_mb(void);
void sk_ram_set_mb(int mb);
