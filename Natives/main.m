#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import <spawn.h>
#import <sys/sysctl.h>

#import "AppDelegate.h"
#import "JavaLauncher.h"
#import "SKBuiltinJIT.h"
#import "config.h"
#import "utils.h"

#include <dirent.h>
#include <errno.h>
#include <libgen.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PT_TRACE_ME 0
#define PT_DETACH 11
int ptrace(int, pid_t, caddr_t, int);

#define fm NSFileManager.defaultManager
extern char **environ;

static bool init_checkForJailbreak(void) {
    if (NSProcessInfo.processInfo.macCatalystApp) {
        return false;
    }
    // Check if posix_spawn is hooked (common jailbreak indicator)
    for (int i = 0; i < _dyld_image_count(); i++) {
        if (strstr(_dyld_get_image_name(i), "/systemhook.dylib") != NULL) {
            return true;
        }
    }
    return opendir("/Applications") != NULL;
}

static void init_setupHomeDirectory(void) {
    setenv("HOME",
           [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask]
               .lastObject.path.stringByDeletingLastPathComponent.UTF8String,
           1);

    BOOL isNotSandboxed = [@(getenv("HOME")).lastPathComponent isEqualToString:NSUserName()];
    NSString *homeDir =
        [NSString stringWithFormat:@"%s/Documents%@", getenv("HOME"), isNotSandboxed ? @"/SKapsule" : @""];

    NSError *error;
    if (![fm fileExistsAtPath:homeDir]) {
        [fm createDirectoryAtPath:homeDir withIntermediateDirectories:YES attributes:nil error:&error];
    }

    if (error) {
        error = nil;
        homeDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).lastObject;
        [fm createDirectoryAtPath:homeDir withIntermediateDirectories:YES attributes:nil error:&error];
    }

    char *resolved = realpath(homeDir.UTF8String, NULL);
    setenv("SKAPSULE_HOME", resolved ?: homeDir.UTF8String, 1);
    free(resolved);
}

// home/ holds the Steam login token and the AES key that seals it, so it lives in Library/, which Files and Finder do
// not show, not in Documents/. An existing Documents/home is moved over once, so nobody has to sign in again.
static void init_setupPrivateHome(void) {
    NSString *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).lastObject;
    NSString *base = [library stringByAppendingPathComponent:@"SKapsule"];
    NSString *privateHome = [base stringByAppendingPathComponent:@"home"];
    NSString *legacy = [@(getenv("SKAPSULE_HOME")) stringByAppendingPathComponent:@"home"];

    [fm createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil];
    if ([fm fileExistsAtPath:legacy] && ![fm fileExistsAtPath:privateHome]) {
        NSError *error = nil;
        if ([fm moveItemAtPath:legacy toPath:privateHome error:&error]) {
            NSLog(@"[Pre-Init] Moved home/ out of Documents");
        } else {
            NSLog(@"[Pre-Init] Could not move home/ out of Documents: %@", error.localizedDescription);
        }
    }
    [fm createDirectoryAtPath:privateHome withIntermediateDirectories:YES attributes:nil error:nil];

    char *resolved = realpath(privateHome.UTF8String, NULL);
    setenv("SKAPSULE_USER_HOME", resolved ?: privateHome.UTF8String, 1);
    free(resolved);
}

// The JVM names crash reports and -Xlog output per pid so nothing overwrites them, and Share Logs would export
// weeks-old runs. Pruned at launch, not exit: the previous run's crash report must survive the relaunch, which is when
// it is shared.
static void prune_logs(NSString *home, NSString *prefix, NSUInteger keep) {
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:home error:nil]) {
        if ([name hasPrefix:prefix]) {
            [matches addObject:name];
        }
    }
    if (matches.count <= keep) {
        return;
    }
    // Newest first, so everything from index `keep` on is surplus.
    [matches sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
      NSDate *da = [fm attributesOfItemAtPath:[home stringByAppendingPathComponent:a] error:nil].fileModificationDate;
      NSDate *db = [fm attributesOfItemAtPath:[home stringByAppendingPathComponent:b] error:nil].fileModificationDate;
      if (!da || !db) {
          return NSOrderedSame;
      }
      return [db compare:da];
    }];
    for (NSUInteger i = keep; i < matches.count; i++) {
        [fm removeItemAtPath:[home stringByAppendingPathComponent:matches[i]] error:nil];
    }
}

// ASAN_OPTIONS cannot be set for a sideloaded app, so use the documented weak hook. Signal handlers stay with the JVM
// (it installs its own for SIGSEGV/SIGBUS and fights ASan otherwise); heap errors use ASan's instrumentation, which
// needs no signals.
const char *__asan_default_options(void);
const char *__asan_default_options(void) {
    return "detect_leaks=0"
           ":handle_segv=0:handle_sigbus=0:handle_sigfpe=0:handle_sigill=0"
           ":allow_user_segv_handler=1"
           ":abort_on_error=0:halt_on_error=1:print_stacktrace=1"
           ":malloc_context_size=30";
}

/// A full disk or closed fd must not stop the reader draining the pipe (the JVM would block on its next print). Unlike
/// NSFileHandle's writeData: (raises on ENOSPC) this gives up on the chunk.
static void write_all(int fd, const char *buf, size_t length) {
    while (length > 0) {
        ssize_t written = write(fd, buf, length);
        if (written < 0 && errno == EINTR) {
            continue;
        }
        if (written <= 0) {
            return;
        }
        buf += written;
        length -= (size_t)written;
    }
}

static void __attribute__((unused)) init_redirectStdio(void) {
    NSString *home = @(getenv("SKAPSULE_HOME"));
    NSString *currName = [home stringByAppendingPathComponent:@"latestlog.txt"];
    NSString *oldName = [home stringByAppendingPathComponent:@"latestlog.old.txt"];
    [fm removeItemAtPath:oldName error:nil];
    [fm moveItemAtPath:currName toPath:oldName error:nil];

    // Keep three: a crash is often only diagnosable next to the runs either side of it.
    prune_logs(home, @"hs_err_pid", 3);
    prune_logs(home, @"vmlog-", 3);
    prune_logs(home, @"vmout-", 3);

    [fm createFileAtPath:currName contents:nil attributes:nil];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:currName];
    if (!file) {
        NSLog(@"[Pre-init] Failed to open %@", currName);
        return;
    }

    // Before touching stdout: if there is no pipe, console output must keep going where it was.
    static int pfd[2];
    if (pipe(pfd) != 0) {
        NSLog(@"[Pre-init] pipe() failed (errno %d); not capturing the log", errno);
        [file closeFile];
        return;
    }

    setvbuf(stdout, 0, _IOLBF, 0);
    setvbuf(stderr, 0, _IONBF, 0);

    // Tee: the original stdout is kept for Xcode / Console.app while everything also goes to latestlog.txt for Share
    // Logs (non-Xcode launches).
    static int origOut;
    origOut = dup(fileno(stdout));

    dup2(pfd[1], fileno(stdout));
    dup2(pfd[1], fileno(stderr));

    int logFd = file.fileDescriptor;  // `file` is captured below, so it outlives the reader
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      ssize_t rsize;
      char buf[2048];
      for (;;) {
          rsize = read(pfd[0], buf, sizeof(buf) - 1);
          if (rsize < 0 && errno == EINTR)
              continue;  // HotSpot's signals land here; quitting would fill the pipe and stall every write
          if (rsize <= 0) break;
          if (origOut >= 0) {
              write_all(origOut, buf, (size_t)rsize);
          }
          // No synchronizeFile: an fsync per <=2KB chunk turned a few MB of log into 1073 MB of disk writes in 8
          // minutes and tripped iOS's daily limit. write(2) hands the data to the kernel, so it survives a process
          // crash, which is all Share Logs needs.
          write_all(logFd, buf, (size_t)rsize);
      }
      [file closeFile];
    });
}

static void init_logDeviceAndVer(void) {
    NSLog(@"[Pre-Init] SKapsule iOS INIT!");
    NSLog(@"[Pre-Init] Version: %@-%s", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"], CONFIG_TYPE);
    NSLog(@"[Pre-Init] Commit: %s (%s)", CONFIG_COMMIT, CONFIG_BRANCH);
    // CONFIG_COMMIT only refreshes when CMake reconfigures, so it cannot tell two builds apart;
    // this stamp is written into Info.plist by every `make payload`.
    NSLog(@"[Pre-Init] Build: %@", NSBundle.mainBundle.infoDictionary[@"SKBuildStamp"] ?: @"unstamped");

    NSString *tsPath = [NSString stringWithFormat:@"%@/../_TrollStore", NSBundle.mainBundle.bundlePath];
    const char *type;
    if (!access(tsPath.UTF8String, F_OK)) {
        type = "TrollStore";
    } else if (isJailbroken) {
        type = "Jailbroken";
    } else {
        type = "Sideloaded";
    }
    NSLog(@"[Pre-Init] Install type: %s", type);
}

// Ports Android's PrefsInstaller: SK's stock defaults force the Guest intro (anonymous_logon=true) and suit no phone
// GPU. The
// ".java/.userPrefs" tail is what FileSystemPreferences appends to -Djava.util.prefs.userRoot (JavaLauncher.m). Written
// once.
static void init_seedGamePrefs(void) {
    NSString *prefsDir =
        [NSString stringWithFormat:@"%s/.userPrefs/.java/.userPrefs/projectx", getenv("SKAPSULE_USER_HOME")];
    NSString *prefsFile = [prefsDir stringByAppendingPathComponent:@"prefs.xml"];
    if ([fm fileExistsAtPath:prefsFile]) {
        // An existing file without the key leaves Auto Target at the game's default (on).
        NSString *existing = [NSString stringWithContentsOfFile:prefsFile encoding:NSUTF8StringEncoding error:nil];
        NSRange end = [existing rangeOfString:@"</map>"];
        if (existing && end.location != NSNotFound && [existing rangeOfString:@"key=\"auto_target\""].location == NSNotFound) {
            NSString *patched = [existing stringByReplacingCharactersInRange:NSMakeRange(end.location, 0)
                                                                  withString:@"  <entry key=\"auto_target\" value=\"false\"/>\n"];
            [patched writeToFile:prefsFile atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        return;
    }

    // Exact shape FileSystemPreferences writes, keys in its alphabetical order.
    NSString *contents = @"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n"
                         @"<!DOCTYPE map SYSTEM \"http://java.sun.com/dtd/preferences.dtd\">\n"
                         @"<map MAP_XML_VERSION=\"1.0\">\n"
                         @"  <entry key=\"anonymous_logon\" value=\"false\"/>\n"
                         @"  <entry key=\"auto_target\" value=\"false\"/>\n"
                         @"  <entry key=\"compatibility_mode\" value=\"true\"/>\n"
                         @"  <entry key=\"cull_transients_prod\" value=\"true\"/>\n"
                         @"  <entry key=\"interface_gain\" value=\"1.0\"/>\n"
                         @"  <entry key=\"render_quality\" value=\"LOW\"/>\n"
                         @"</map>\n";

    [fm createDirectoryAtPath:prefsDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *error = nil;
    if ([contents writeToFile:prefsFile atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        NSLog(@"[Pre-Init] Seeded default projectx prefs");
    } else {
        NSLog(@"[Pre-Init] Failed to seed projectx prefs: %@", error.localizedDescription);
    }
}

static void init_setupGameDirs(void) {
    const char *home = getenv("SKAPSULE_HOME");
    const char *userHome = getenv("SKAPSULE_USER_HOME");
    NSArray *dirsToCreate = @[
        [NSString stringWithFormat:@"%s/sk", home],
        [NSString stringWithFormat:@"%s/sk/rsrc", home],
        [NSString stringWithFormat:@"%s/sk/crucible", home],
        [NSString stringWithFormat:@"%s/sk/tmp", home],
        [NSString stringWithFormat:@"%s/.userPrefs", userHome],
        [NSString stringWithFormat:@"%s/.systemPrefs", userHome],
    ];
    for (NSString *dir in dirsToCreate) {
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    // The game tree is re-downloadable and home/ holds the Steam login token and prefs; neither
    // belongs in a backup. Set on the directories, so it covers everything beneath them.
    skExcludeFromBackup([NSString stringWithFormat:@"%s/sk", home]);
    skExcludeFromBackup(@(userHome));
    skExcludeFromBackup(SKBuiltinJIT.pairingPath.stringByDeletingLastPathComponent);
    init_seedGamePrefs();
}

int main(int argc, char *argv[]) {
    // libjli re-invokes main() (via apple_main) on the thread that must run the main class: forward that re-entry back
    // into JLI_Launch (JAVA_STARTED_ON_FIRST_THREAD stops recursion); parking here deadlocks the launch. As
    // Amethyst-iOS.
    if (pJLI_Launch) {
        NSLog(@"[Pre-init] libjli main() re-entry — forwarding into JLI_Launch");
        return pJLI_Launch(argc, (const char **)argv, 0, NULL, 0, NULL, "25-internal", "25", "java", "openjdk", 0, 1, 0,
                           1);
    }

    if (argc == 2 && strlen(argv[1]) == 0) {
        // Child process for JIT enablement via PT_TRACE_ME
        int ret = ptrace(PT_TRACE_ME, 0, 0, 0);
        return ret;
    }

    isJailbroken = init_checkForJailbreak();
    [SKBuiltinJIT noteLaunchState];  // before anything attaches: a jailbreak marks apps as debugged at launch
    init_setupHomeDirectory();
    init_setupPrivateHome();
    init_redirectStdio();  // tees console output to latestlog.txt for Share Logs
    init_logDeviceAndVer();
    init_setupGameDirs();
    skStageJITScriptToDocuments();  // make the JIT script importable in StikJIT
    skInstallJITTrapGuard();

    // If sandbox is disabled (TrollStore), enable JIT via PT_TRACE_ME
    if (!isJITEnabled(YES) && getEntitlementValue(@"com.apple.private.security.no-sandbox")) {
        NSLog(@"[Pre-init] no-sandbox: trying to enable JIT");
        int pid;
        int ret = posix_spawnp(&pid, argv[0], NULL, NULL, (char *[]){argv[0], "", NULL}, environ);
        if (ret == 0) {
            waitpid(pid, NULL, WUNTRACED);
            ptrace(PT_DETACH, pid, NULL, 0);
            kill(pid, SIGTERM);
            wait(NULL);
            if (isJITEnabled(YES)) {
                NSLog(@"[Pre-init] JIT enabled with PT_TRACE_ME");
            }
        }
    }

    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
