// Boots the embedded JRE 25 for SkBootstrap, translating sklauncher.c's JVM args to JLI_Launch.

#include <dlfcn.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#import <mach-o/dyld.h>
#include "utils.h"

#include <dlfcn.h>
#include <pthread.h>
#import "JavaLauncher.h"
#import "NativeBridge.h"
#import "SKInstaller.h"
#include "jni.h"

extern void register_glfw_natives(JNIEnv *env, jclass glfwClass);
void register_sk_natives_if_needed(void);

#define fm NSFileManager.defaultManager

JLI_Launch_func *pJLI_Launch = NULL;

static void init_loadSKEnv(void) {
    setenv("LD_LIBRARY_PATH", "", 1);
    setenv("LIBGL_NOINTOVLHACK", "1", 1);
    setenv("LIBGL_NORMALIZE", "1", 1);

    // Run JVM on its own thread (iOS requires main thread for UI)
    setenv("HACK_IGNORE_START_ON_FIRST_THREAD", "1", 1);

    // iOS 26+ TXM: the AngelAuraMC libjvm dlsym's DeviceHasTXM() from the host (utils.m), else reads XNU_HAS_TXM; the
    // env var is a fallback so the VM takes its mirror-mapped codegen path on real TXM devices.
    if (DeviceHasJITFlags(JIT_FLAG_HAS_TXM)) {
        setenv("XNU_HAS_TXM", "1", 1);
    }
}

static void skUnsetSteamEnv(void) {
    unsetenv("SK_WEB_USER");
    unsetenv("SK_WEB_PASS");
    unsetenv("SK_LOGIN_HOST");
}

int launchJVM(NSString *webUser, NSString *webPass, NSString *loginHost, BOOL isSteam, int width, int height) {
    NSLog(@"[JavaLauncher] Beginning JVM launch");

    init_loadSKEnv();

    // Codesigned at build time; a dyld validation bypass is no longer needed and corrupts dyld4 memory on iOS 17.

    NSString *javaHome = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"jre25"];
    if (![fm fileExistsAtPath:[javaHome stringByAppendingPathComponent:@"lib/libjli.dylib"]]) {
        NSLog(@"[JavaLauncher] No JRE found in bundle; cannot launch");
        [SKNativeBridge onLaunchStatus:@"Error: JRE not found"];
        return 1;
    }

    setenv("JAVA_HOME", javaHome.UTF8String, 1);
    NSLog(@"[JavaLauncher] JAVA_HOME = %@", javaHome);
    // The VM needs <java.home>/lib/modules: log what is installed, as a signing service can alter the bundle and leave
    // no other trace.
    for (NSString *rel in @[@"lib/modules", @"lib/libjimage.dylib", @"lib/server/libjvm.dylib"]) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:[javaHome stringByAppendingPathComponent:rel] error:nil];
        NSLog(@"[JavaLauncher] %@: %@", rel,
              attrs ? [NSString stringWithFormat:@"%llu bytes, %@", [attrs fileSize], attrs[NSFileType]] : @"MISSING");
    }

    const char *home = getenv("SKAPSULE_HOME");
    const char *userHome = getenv("SKAPSULE_USER_HOME");
    NSString *bundlePath = NSBundle.mainBundle.bundlePath;

    NSString *libjliPath = [NSString stringWithFormat:@"%@/lib/libjli.dylib", javaHome];
    setenv("INTERNAL_JLI_PATH", libjliPath.UTF8String, 1);

    [SKNativeBridge onLaunchStatus:@"Loading JVM…"];
    void *libjli = dlopen(libjliPath.UTF8String, RTLD_GLOBAL);
    if (!libjli) {
        const char *err = dlerror();
        NSLog(@"[JavaLauncher] dlopen libjli failed: %s", err);
        [SKNativeBridge onLaunchStatus:[NSString stringWithFormat:@"JVM load failed: %s", err]];
        return 1;
    }

    pJLI_Launch = (JLI_Launch_func *)dlsym(libjli, "JLI_Launch");
    if (!pJLI_Launch) {
        NSLog(@"[JavaLauncher] JLI_Launch symbol not found");
        [SKNativeBridge onLaunchStatus:@"JLI_Launch not found in JRE"];
        return 1;
    }

    // Natives are registered on a background thread once the VM is up (main() forwards into JLI_Launch, so not there).
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0),
                   ^{ register_sk_natives_if_needed(); });

    int margc = -1;
    const char *margv[200];
    // Every dynamic argument is strdup'd: UTF8String of an ARC temporary can dangle once the
    // statement ends. They are never freed on purpose; the JVM keeps argv for the process lifetime.

    margv[++margc] = strdup([NSString stringWithFormat:@"%@/bin/java", javaHome].UTF8String);

    int allocMB = sk_ram_get_mb();
    NSLog(@"[JavaLauncher] Max RAM: %d MB", allocMB);
    margv[++margc] = "-Xms128M";
    margv[++margc] = strdup([NSString stringWithFormat:@"-Xmx%dM", allocMB].UTF8String);

    margv[++margc] = strdup([NSString stringWithFormat:@"-Djava.library.path=%@/Frameworks", bundlePath].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Dappdir=%s/sk", home].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Dresource_dir=%s/sk/rsrc", home].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Dcrucible.dir=%s/sk/crucible", home].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Djava.io.tmpdir=%s/sk/tmp", home].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Duser.home=%s", userHome].UTF8String);
    margv[++margc] =
        strdup([NSString stringWithFormat:@"-Djava.util.prefs.userRoot=%s/.userPrefs", userHome].UTF8String);
    margv[++margc] =
        strdup([NSString stringWithFormat:@"-Djava.util.prefs.systemRoot=%s/.systemPrefs", userHome].UTF8String);
    margv[++margc] =
        strdup(@"-Djava.util.prefs.PreferencesFactory=java.util.prefs.FileSystemPreferencesFactory".UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-Duser.dir=%s/sk", home].UTF8String);
    margv[++margc] =
        strdup([NSString stringWithFormat:@"-Duser.timezone=%@", NSTimeZone.localTimeZone.name].UTF8String);
    margv[++margc] = strdup([NSString stringWithFormat:@"-DUIScreen.maximumFramesPerSecond=%d",
                                                       (int)UIScreen.mainScreen.maximumFramesPerSecond]
                                .UTF8String);

    margv[++margc] = "-Dorg.lwjgl.glfw.checkThread0=false";
    margv[++margc] = "-Dorg.lwjgl.system.allocator=system";
    margv[++margc] =
        strdup([NSString stringWithFormat:@"-Dorg.lwjgl.system.SharedLibraryExtractPath=%@/Frameworks", bundlePath]
                   .UTF8String);
    margv[++margc] = "-Dorg.lwjgl.util.NoChecks=true";

    margv[++margc] = "-Dcom.threerings.froth.disable_steam_api=true";
    margv[++margc] = "-Dno_log_redir=true";
    // Re-drives getdown's unpack from unpacked.dat instead of the install-time side effect: a wiped sk/rsrc stays empty
    // otherwise.
    margv[++margc] = "-Dcheck_unpacked=true";
    margv[++margc] = "-Dsilent=launch";

    NSString *frenchpressJar = [NSString stringWithFormat:@"%s/frenchpress/frenchpress.jar", home];
    if (isSteam && [fm fileExistsAtPath:frenchpressJar]) {
        margv[++margc] = strdup([NSString stringWithFormat:@"-Dfrenchpress.jar=%@", frenchpressJar].UTF8String);
        margv[++margc] = "-Dfrenchpress.credentialPrompt=com.skarm.launcher.bootstrap.NativeBridgePrompt";

        NSString *credFile = SKInstaller.credFilePath;
        setenv("FRENCHPRESS_CRED_FILE", credFile.UTF8String, 1);
        [fm createDirectoryAtPath:[credFile stringByDeletingLastPathComponent]
            withIntermediateDirectories:YES
                             attributes:nil
                                  error:nil];
    }

    // Quick login for Web mode: SkBootstrap hands it to the game as username then password.
    if (!isSteam && webUser.length > 0 && webPass.length > 0) {
        setenv("SK_WEB_USER", webUser.UTF8String, 1);
        setenv("SK_WEB_PASS", webPass.UTF8String, 1);
        if (loginHost.length > 0) setenv("SK_LOGIN_HOST", loginHost.UTF8String, 1);
    }

    margv[++margc] = "--add-opens=java.base/java.lang=ALL-UNNAMED";
    margv[++margc] = "--add-opens=java.base/java.util=ALL-UNNAMED";
    margv[++margc] = "--enable-native-access=ALL-UNNAMED";

    // -XstartOnFirstThread is deliberately not passed: it drives the macOS launcher's first-thread marshaling, SK's GL
    // runs off the main thread (org.lwjgl.glfw.checkThread0=false) and the libjli main() re-entry is forwarded into
    // JLI_Launch (main.m).
    margv[++margc] = "-XX:-CreateCoredumpOnCrash";
    // The crash report goes to SKAPSULE_HOME (Documents) so Files / Share Logs can reach it; the default container tmp
    // is not user-accessible.
    margv[++margc] = strdup([NSString stringWithFormat:@"-XX:ErrorFile=%s/hs_err_pid%%p.log", home].UTF8String);
    // The VM's own output goes straight to a file: an init failure prints its reason and _exit()s before main.m's pipe
    // reader can copy it to latestlog.txt, which only ever showed "Error occurred during initialization of VM".
    margv[++margc] = "-XX:+UnlockDiagnosticVMOptions";
    margv[++margc] = "-XX:+LogVMOutput";
    margv[++margc] = strdup([NSString stringWithFormat:@"-XX:LogFile=%s/vmout-%%p.log", home].UTF8String);
    // NMT canaries every os::malloc and validates on free: a stray write into the JVM C-heap (as in the 2026-08-19
    // 12:14 crash) is caught with its allocation site instead of taking down a random later victim.
    margv[++margc] = "-XX:NativeMemoryTracking=summary";
    // The JIT mapping is sized from this and StikDebug maps all of it RW+RX file-backed, so every code-cache write
    // counts against iOS's daily disk-write allowance (1073 MB dirtied in 66s tripped the cap and throttled the app;
    // max_used was 15MB). 64M is 4x peak.
    margv[++margc] = "-XX:ReservedCodeCacheSize=64M";
    margv[++margc] = "-XX:+UnlockExperimentalVMOptions";
    margv[++margc] = "-XX:+DisablePrimordialThreadGuardPages";
    // SerialGC, as KnightLauncher's default for this game. G1 crashed entering Haven (SIGSEGV on a GC worker in
    // G1CodeRootSetHashTable::bulk_remove, a corrupt bucket in the per-region nmethod table, reached via
    // unload_classes_and_code after LambdaForm hidden classes unload during zone load). Serial/Parallel have no
    // G1CodeRootSet (one global ScavengableNMethods list) so those frames cannot run, and class unloading still
    // reclaims code cache and metaspace. SK's live set is small (~200MB in Haven), which suits Serial.
    margv[++margc] = "-XX:+UseSerialGC";
    // From KnightLauncher; matters more here: an explicit System.gc() under SerialGC is a full stop-the-world
    // collection.
    margv[++margc] = "-XX:+DisableExplicitGC";
    // Also from KnightLauncher: SK keeps textures and models behind soft references and the default (1000 ms per free
    // MB) retains them too long.
    margv[++margc] = "-XX:SoftRefLRUPolicyMSPerMB=10";
    // Next to the hs_err file so Share Logs picks it up; confirms the GC change on-device.
    margv[++margc] = strdup([NSString stringWithFormat:@"-Xlog:gc,class+unload=info,codecache=info:file=%s/"
                                                       @"vmlog-%%p.log:uptime,level,tags:filecount=3,filesize=4M",
                                                       home]
                                .UTF8String);
    // iOS 26+ TXM forbids plain RWX JIT pages: the mirror-mapped CodeCache (separate RW and RX views of the same pages)
    // is the W^X path. As Amethyst-iOS.
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) {
        margv[++margc] = "-XX:+MirrorMappedCodeCache";
    }
    // Broken on Java 25 in a jailed iOS address space: without the extended-virtual-addressing entitlement the
    // compressed class space lands too high for shift 0 and the VM aborts at compressedKlass.cpp. Disabled unless the
    // entitlement is present. As Amethyst-iOS.
    if (!getEntitlementValue(@"com.apple.developer.kernel.extended-virtual-addressing")) {
        margv[++margc] = "-XX:-UseCompressedClassPointers";
    }
    // -XX:+SuppressFatalErrorMessage is omitted during JIT bring-up so HotSpot's crash report reaches the console;
    // re-add once stable.

    NSString *cacioDir = [NSString stringWithFormat:@"%s/cacio", home];
    if ([fm fileExistsAtPath:cacioDir]) {
        NSString *cacioBootcp =
            [NSString stringWithFormat:@"-Xbootclasspath/a:%@/cacio-shared.jar:%@/cacio-tta.jar", cacioDir, cacioDir];
        margv[++margc] = strdup(cacioBootcp.UTF8String);
        margv[++margc] = strdup([NSString stringWithFormat:@"-javaagent:%@/cacio-tta.jar", cacioDir].UTF8String);
        margv[++margc] = "-Djava.awt.headless=false";
        margv[++margc] = "-Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit";
        margv[++margc] = "-Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment";
        int sw = width > 0 ? width : 1280;
        int sh = height > 0 ? height : 720;
        margv[++margc] = strdup([NSString stringWithFormat:@"-Dcacio.managed.screensize=%dx%d", sw, sh].UTF8String);
        margv[++margc] = "-Dsun.font.fontmanager=com.github.caciocavallosilano.cacio.ctc.CTCFontManager";
        margv[++margc] = "-Dcacio.font.fontmanager=com.github.caciocavallosilano.cacio.ctc.CTCFontManager";
        margv[++margc] = "-Dcacio.font.fontscaler=sun.font.FreetypeFontScaler";
        margv[++margc] =
            strdup([NSString stringWithFormat:@"-Dsun.java2d.fontpath=%@/jre25/lib/fonts", bundlePath].UTF8String);
        // JDK 25 shapes text with an FFM HarfBuzz binding (sun.font.HBShaper) whose clinit builds upcall stubs, which
        // crash this mirror-mapped code cache (SIGBUS in CodeBlob::CodeBlob from UpcallStub::create). false selects the
        // older JNI path, which libfontmanager still exports (Java_sun_font_SunLayoutEngine_shape) and needs none.
        margv[++margc] = "-Dsun.font.layout.ffm=false";

        margv[++margc] = "--add-exports=java.desktop/java.awt=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/java.awt.peer=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.image=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.event=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.awt.datatransfer=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.java2d=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.java2d.pipe=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/sun.font=ALL-UNNAMED";
        margv[++margc] = "--add-exports=java.desktop/java.awt.dnd.peer=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/java.awt=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/sun.java2d=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.base/java.lang.reflect=ALL-UNNAMED";
        margv[++margc] = "--add-opens=java.desktop/sun.font=ALL-UNNAMED";

        NSLog(@"[JavaLauncher] cacio AWT bridge enabled (dir=%@)", cacioDir);
    }

    margv[++margc] = strdup(
        [NSString stringWithFormat:@"-Dorg.lwjgl.opengl.libname=%@/Frameworks/libgl4es.dylib", bundlePath].UTF8String);
    margv[++margc] = strdup(
        [NSString stringWithFormat:@"-Dorg.lwjgl.openal.libname=%@/Frameworks/libopenal.dylib", bundlePath].UTF8String);
    setenv("BUNDLE_PATH", bundlePath.UTF8String, 1);

    NSString *libsPath = [NSString stringWithFormat:@"%@/libs", bundlePath];
    NSString *classpath = [NSString stringWithFormat:@"%@/*", libsPath];
    // The editors (Silverweave) open "rsrc" relative to the working directory, as the desktop launcher runs them from the
    // game folder, and find the game's jar by name through the system class loader (their item catalog).
    const char *editor = getenv("SK_EDITOR_CLASS");
    if (editor && *editor) {
        NSString *gameDir = [NSString stringWithFormat:@"%s/sk", home];
        if (chdir(gameDir.UTF8String) != 0) NSLog(@"[JavaLauncher] chdir %@ failed: %d", gameDir, errno);
        classpath = [classpath stringByAppendingFormat:@":%@/code/projectx-pcode.jar", gameDir];
    }
    margv[++margc] = "-cp";
    margv[++margc] = strdup(classpath.UTF8String);

    margv[++margc] = "com.skarm.launcher.bootstrap.SkBootstrap";

    margv[++margc] = strdup([NSString stringWithFormat:@"%s/sk", home].UTF8String);

    NSLog(@"[JavaLauncher] JLI_Launch with %d args", margc + 1);
    for (int i = 0; i <= margc; i++) {
        NSLog(@"[JavaLauncher]   argv[%d] = %s", i, margv[i]);
    }

    // Reset signal handlers before handing control to the JVM
    signal(SIGSEGV, SIG_DFL);
    signal(SIGPIPE, SIG_IGN);  // a write to a closed pipe or socket must fail with EPIPE, not end the app
    signal(SIGBUS, SIG_DFL);
    signal(SIGILL, SIG_DFL);
    signal(SIGFPE, SIG_DFL);

    [SKNativeBridge onLaunchStatus:@"Launching Spiral Knights…"];

    int ret = pJLI_Launch(++margc, margv, 0, NULL, 0, NULL, "25-internal", "25", "java", "openjdk",
                          0,   // javaargs
                          1,   // cpwildcard
                          0,   // javaw
                          1);  // ergo
    skUnsetSteamEnv();
    return ret;
}


JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeLaunchStatus(JNIEnv *env, jclass clazz,
                                                                                        jstring status_text) {
    const char *text = (*env)->GetStringUTFChars(env, status_text, NULL);
    if (text != NULL) {
        NSString *nsText = [NSString stringWithUTF8String:text];
        [SKNativeBridge onLaunchStatus:nsText];
        (*env)->ReleaseStringUTFChars(env, status_text, text);
    }
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeCombatState(JNIEnv *env, jclass clazz,
                                                                                       jint state) {
    [SKNativeBridge onCombatState:state];
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSteamKeepAlive(JNIEnv *env, jclass clazz,
                                                                                          jboolean active) {
    // Stubbed so frenchpress does not crash; iOS needs no keep-alive service.
}

static NSString *skJString(JNIEnv *env, jstring s) {
    if (s == NULL) return @"";
    // UTF-16, not the JNI "UTF" calls: those are modified UTF-8, which NSString cannot read for characters outside the
    // BMP.
    const jchar *chars = (*env)->GetStringChars(env, s, NULL);
    if (chars == NULL) return @"";
    NSString *ns = [NSString stringWithCharacters:chars length:(NSUInteger)(*env)->GetStringLength(env, s)];
    (*env)->ReleaseStringChars(env, s, chars);
    return ns;
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeShowSignIn(JNIEnv *env, jclass clazz,
                                                                                      jstring challenge_url,
                                                                                      jstring qr_modules) {
    [SKNativeBridge onShowSignIn:skJString(env, challenge_url) modules:skJString(env, qr_modules)];
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeHideSignIn(JNIEnv *env, jclass clazz) {
    [SKNativeBridge onHideSignIn];
}

JNIEXPORT jboolean JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSignInCancelled(JNIEnv *env,
                                                                                               jclass clazz) {
    return [SKNativeBridge signInCancelled] ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeShowSignInForm(JNIEnv *env, jclass clazz,
                                                                                          jstring kind, jstring detail,
                                                                                          jboolean retry) {
    NSString *detailText = detail ? skJString(env, detail) : nil;
    [SKNativeBridge onShowSignInForm:skJString(env, kind) detail:detailText retry:retry == JNI_TRUE];
}

JNIEXPORT jboolean JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSignInPasswordRequested(JNIEnv *env,
                                                                                                       jclass clazz) {
    return [SKNativeBridge signInPasswordRequested] ? JNI_TRUE : JNI_FALSE;
}

/// NULL for nil: how the JVM side tells "nothing submitted" from an empty value.
static jstring skNewJString(JNIEnv *env, NSString *s) {
    if (!s) return NULL;
    NSUInteger length = s.length;
    unichar *chars = malloc(MAX(length, 1) * sizeof(unichar));
    [s getCharacters:chars range:NSMakeRange(0, length)];
    jstring result = (*env)->NewString(env, chars, (jsize)length);
    free(chars);
    return result;
}

JNIEXPORT jstring JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeTakeSignInCredentials(JNIEnv *env,
                                                                                                    jclass clazz) {
    return skNewJString(env, [SKNativeBridge takeSignInCredentials]);
}

JNIEXPORT jstring JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeTakeSignInGuardCode(JNIEnv *env,
                                                                                                  jclass clazz) {
    return skNewJString(env, [SKNativeBridge takeSignInGuardCode]);
}

JNIEXPORT void JNICALL Java_com_skarm_launcher_bootstrap_SkBootstrap_registerGlfwNatives(JNIEnv *env, jclass clazz,
                                                                                         jclass glfwClass) {
    extern void register_glfw_natives(JNIEnv * env, jclass glfwClass);
    register_glfw_natives(env, glfwClass);
}

static void register_sk_natives(void) {
    static BOOL registered = NO;
    if (registered) return;

    typedef jint (*JNI_GetCreatedJavaVMs_func)(JavaVM **, jsize, jsize *);
    JNI_GetCreatedJavaVMs_func getVMs = NULL;

    // Bounded, so a JVM that never comes up fails loudly instead of spinning this thread forever.
    const int kPollIntervalUs = 10000;
    const int kMaxPolls = 120 * (1000000 / kPollIntervalUs);  // 120 s
    int polls = 0;
    while (!getVMs) {
        getVMs = (JNI_GetCreatedJavaVMs_func)dlsym(RTLD_DEFAULT, "JNI_GetCreatedJavaVMs");
        if (!getVMs) {
            if (++polls > kMaxPolls) {
                NSLog(@"[JavaLauncher] Timed out waiting for libjvm; natives not registered");
                return;
            }
            usleep(kPollIntervalUs);
        }
    }

    JavaVM *jvm = NULL;
    jsize count = 0;

    polls = 0;
    while (count == 0 || jvm == NULL) {
        getVMs(&jvm, 1, &count);
        if (count == 0 || jvm == NULL) {
            if (++polls > kMaxPolls) {
                NSLog(@"[JavaLauncher] Timed out waiting for the JVM; natives not registered");
                return;
            }
            usleep(kPollIntervalUs);
        }
    }

    JNIEnv *env = NULL;
    if ((*jvm)->AttachCurrentThread(jvm, &env, NULL) != JNI_OK) {
        NSLog(@"[JavaLauncher] Failed to attach thread for JNI registration");
        return;
    }

    if (env) {
        jclass cls = NULL;
        polls = 0;
        while (!cls) {
            cls = (*env)->FindClass(env, "com/skarm/launcher/bootstrap/SkBootstrap");
            if (!cls) {
                (*env)->ExceptionClear(env);
                if (++polls > kMaxPolls) {
                    NSLog(@"[JavaLauncher] Timed out waiting for SkBootstrap");
                    (*jvm)->DetachCurrentThread(jvm);
                    return;
                }
                usleep(kPollIntervalUs);
            }
        }

        JNINativeMethod methods[] = {
            {"nativeLaunchStatus", "(Ljava/lang/String;)V",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeLaunchStatus},
            {"nativeSteamKeepAlive", "(Z)V",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSteamKeepAlive},
            {"nativeShowSignIn", "(Ljava/lang/String;Ljava/lang/String;)V",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeShowSignIn},
            {"nativeHideSignIn", "()V", (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeHideSignIn},
            {"nativeSignInCancelled", "()Z",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSignInCancelled},
            {"nativeShowSignInForm", "(Ljava/lang/String;Ljava/lang/String;Z)V",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeShowSignInForm},
            {"nativeSignInPasswordRequested", "()Z",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeSignInPasswordRequested},
            {"nativeTakeSignInCredentials", "()Ljava/lang/String;",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeTakeSignInCredentials},
            {"nativeTakeSignInGuardCode", "()Ljava/lang/String;",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeTakeSignInGuardCode},
            {"registerGlfwNatives", "(Ljava/lang/Class;)V",
             (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_registerGlfwNatives},
        };
        jint rc = (*env)->RegisterNatives(env, cls, methods, sizeof(methods) / sizeof(methods[0]));
        if (rc != 0) {
            NSLog(@"[JavaLauncher] RegisterNatives on SkBootstrap failed: rc=%d (an sk-bootstrap.jar older than the "
                  @"app?)",
                  rc);
            (*env)->ExceptionClear(env);
        }
        // Alone, because RegisterNatives stops at a method the jar lacks: a stale sk-bootstrap.jar (one without the
        // combat hook) must lose only the combat buttons' signal, never the GLFW input natives above.
        JNINativeMethod combat[] = {
            {"nativeCombatState", "(I)V", (void *)&Java_com_skarm_launcher_bootstrap_SkBootstrap_nativeCombatState},
        };
        if ((*env)->RegisterNatives(env, cls, combat, 1) != 0) {
            NSLog(@"[JavaLauncher] nativeCombatState not in sk-bootstrap.jar; the combat buttons stay on");
            (*env)->ExceptionClear(env);
        }
        registered = YES;
        NSLog(@"[JavaLauncher] Successfully registered JNI natives for SkBootstrap!");

        // Loading libawt_headless and libprefs via System.loadLibrary from JNI (null caller class) puts them in the
        // Bootstrap ClassLoader, which fixes the iOS two-level-namespace issue for all core classes.
        jclass sysCls = (*env)->FindClass(env, "java/lang/System");
        if (sysCls) {
            jmethodID loadLib = (*env)->GetStaticMethodID(env, sysCls, "loadLibrary", "(Ljava/lang/String;)V");
            if (loadLib) {
                jstring awt = (*env)->NewStringUTF(env, "awt_headless");
                (*env)->CallStaticVoidMethod(env, sysCls, loadLib, awt);
                if ((*env)->ExceptionCheck(env)) {
                    (*env)->ExceptionDescribe(env);
                    (*env)->ExceptionClear(env);
                }
                (*env)->DeleteLocalRef(env, awt);

                jstring prefs = (*env)->NewStringUTF(env, "prefs");
                (*env)->CallStaticVoidMethod(env, sysCls, loadLib, prefs);
                if ((*env)->ExceptionCheck(env)) {
                    (*env)->ExceptionDescribe(env);
                    (*env)->ExceptionClear(env);
                }
                (*env)->DeleteLocalRef(env, prefs);
                NSLog(@"[JavaLauncher] Pre-loaded awt_headless and prefs into Bootstrap ClassLoader");
            }
        }

        // Credentials reached frenchpress through the environment: force Java to capture it into ProcessEnvironment (as
        // on Android), then unset the variables so the password is not readable from the process environment for the
        // session.
        if (sysCls) {
            jmethodID getenvAll = (*env)->GetStaticMethodID(env, sysCls, "getenv", "()Ljava/util/Map;");
            if (getenvAll) {
                jobject envMap = (*env)->CallStaticObjectMethod(env, sysCls, getenvAll);
                if ((*env)->ExceptionCheck(env)) {
                    (*env)->ExceptionClear(env);
                } else if (envMap) {
                    (*env)->DeleteLocalRef(env, envMap);
                    skUnsetSteamEnv();
                }
            }
            (*env)->DeleteLocalRef(env, sysCls);
        }

        (*jvm)->DetachCurrentThread(jvm);
    }
}

void register_sk_natives_if_needed(void) {
    register_sk_natives();
    // Every exit above (timeouts, attach failure) must still clear the credentials.
    skUnsetSteamEnv();
}
