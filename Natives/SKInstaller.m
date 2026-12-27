#import "SKInstaller.h"
#import "SKZipUtils.h"
#import "config.h"
#include <stdatomic.h>

#define fm NSFileManager.defaultManager
#define SK_MANIFEST_URL @"https://gamemedia2.spiralknights.com/spiral/latest/getdown.txt"
#define VERSION_MARKER @".skapsule_installed_v2"

@implementation SKInstaller

+ (BOOL)isInstalled {
    const char *home = getenv("SKAPSULE_HOME");
    if (!home) return NO;

    NSString *manifest = [NSString stringWithFormat:@"%s/sk/getdown.txt", home];
    if (![fm fileExistsAtPath:manifest]) return NO;
    // Without digests no install finished, so the manifest is fetched again.
    if (![fm fileExistsAtPath:[NSString stringWithFormat:@"%s/sk/digest2.txt", home]]) return NO;

    NSString *marker = [NSString stringWithFormat:@"%s/%@", home, VERSION_MARKER];
    if (![fm fileExistsAtPath:marker]) return NO;

    // Verify version/commit matches current build to trigger re-staging on updates
    NSString *markerContent = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil];
    NSString *currentVersion =
        [NSString stringWithFormat:@"%@-%s", NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"], CONFIG_COMMIT];

    return [markerContent isEqualToString:currentVersion];
}

/**
 * Every launch, not just on a version bump: an app update that rebuilt frenchpress or cacio from the same commit leaves
 * the marker untouched and the game would keep loading last month's jar. Files are compared first: a few stat() calls
 * in steady state.
 */
/**
 * Getdown calls a resource valid when the file and its .jarv marker exist (Resource.isMarkedValid) and never re-hashes,
 * so a jar our mod path rewrote into something zip cannot read stays broken: the game dies with "Unable to locate
 * resource" and an NPE in its config code, the overlay still on the last download status.
 */
+ (void)repairGameJars {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    if (!homeEnv) return;

    // Canary: the first entry SK's ConfigManager asks for; unreachable means nothing else in that jar loads either.
    // config.jar's is the one the connection edit needs, and without it every launch stops there.
    [self repairJar:@"projectx-config.jar" canary:@"rsrc/config/manager.properties" home:homeEnv];
    [self repairJar:@"config.jar" canary:@"deployment.properties" home:homeEnv];
}

+ (void)repairJar:(NSString *)name canary:(NSString *)entry home:(const char *)homeEnv {
    NSString *jar = [NSString stringWithFormat:@"%s/sk/code/%@", homeEnv, name];
    if (![fm fileExistsAtPath:jar]) return;
    if ([SKZipUtils zipFile:jar containsEntry:entry]) return;

    // Refetching replaces the jar, losing baked-in mods: right only because the alternative is a client that cannot
    // start, so log it.
    NSLog(@"[SKInstaller] %@ yields no %@; refetching (mods in it will need re-applying)", name, entry);
    [self dropGetdownResource:jar];
}

/**
 * Getdown unpacks "uresource" bundles once, writes a ".jarv" marker and never looks again, while mod apply/remove
 * rebuilds the tree by hand, so an interrupted run leaves jars and markers with nothing extracted. Only the markers are
 * deleted: the jars still match digest.txt, so nothing is re-downloaded. Never do this to a jar we rewrote: the digest
 * mismatches and getdown undoes the mods.
 */
+ (void)repairUnpackedResources {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    if (!homeEnv) return;

    NSString *rsrcDir = [NSString stringWithFormat:@"%s/sk/rsrc", homeEnv];
    // Canary: one of the UI descriptors the client loads before it can draw anything.
    NSString *canary = [rsrcDir stringByAppendingPathComponent:@"ui/hud/default/chatoverlay.dat"];
    NSString *marker =
        [[rsrcDir stringByDeletingLastPathComponent] stringByAppendingPathComponent:SKRsrcRebuildingMarker];
    BOOL interrupted = [fm fileExistsAtPath:marker];
    [fm removeItemAtPath:marker error:nil];
    if (!interrupted && [fm fileExistsAtPath:canary]) return;

    NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:rsrcDir error:nil];
    NSUInteger dropped = 0;
    for (NSString *name in entries) {
        if (![name.pathExtension isEqualToString:@"jarv"]) continue;
        [fm removeItemAtPath:[rsrcDir stringByAppendingPathComponent:name] error:nil];
        dropped++;
    }
    // crucible.jar is a uresource too, and it sits beside rsrc rather than inside it.
    NSString *crucibleMarker = [NSString stringWithFormat:@"%s/sk/crucible.jarv", homeEnv];
    if ([fm fileExistsAtPath:crucibleMarker]) {
        [fm removeItemAtPath:crucibleMarker error:nil];
        dropped++;
    }

    if (dropped > 0) {
        NSLog(@"[SKInstaller] rsrc bundles are not unpacked; cleared %lu marker(s) to force it",
              (unsigned long)dropped);
    }
}

/// Removes a resource and the ".jarv" marker that makes getdown skip re-validating it.
+ (void)dropGetdownResource:(NSString *)path {
    [fm removeItemAtPath:path error:nil];
    [fm removeItemAtPath:[path stringByAppendingString:@"v"] error:nil];
}

+ (void)refreshStagedJars {
    const char *home = getenv("SKAPSULE_HOME");
    if (!home) return;
    [self stageBundledJarsInto:home progress:^(NSString *status){}];
}

+ (BOOL)installWithProgress:(void (^)(NSString *))progress {
    const char *home = getenv("SKAPSULE_HOME");
    if (!home) {
        NSLog(@"[SKInstaller] SKAPSULE_HOME unset; cannot install");
        return NO;
    }

    [self stageBundledJarsInto:home progress:progress];

    // No digests means no install finished, and an old manifest may name a version the server has dropped.
    NSString *digestPath = [NSString stringWithFormat:@"%s/sk/digest2.txt", home];
    NSString *manifestPath = [NSString stringWithFormat:@"%s/sk/getdown.txt", home];
    if (![fm fileExistsAtPath:manifestPath] || ![fm fileExistsAtPath:digestPath]) {
        progress(@"Fetching SK manifest…");
        [self downloadManifest:manifestPath];
        if (![fm fileExistsAtPath:manifestPath]) {
            NSLog(@"[SKInstaller] Installation failed: manifest not available");
            return NO;
        }
    }

    // Write version marker with current build info
    NSString *marker = [NSString stringWithFormat:@"%s/%@", home, VERSION_MARKER];
    NSString *currentVersion =
        [NSString stringWithFormat:@"%@-%s", NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"], CONFIG_COMMIT];
    [currentVersion writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];

    progress(@"Runtime ready.");
    NSLog(@"[SKInstaller] Installation complete");
    return YES;
}

+ (void)stageBundledJarsInto:(const char *)home progress:(void (^)(NSString *))progress {
    NSString *bundlePath = NSBundle.mainBundle.bundlePath;

    // 1. Stage JARs from the app bundle to SKAPSULE_HOME
    progress(@"Staging bootstrap JARs…");
    [self stageDir:[bundlePath stringByAppendingPathComponent:@"libs"]
             toDir:[NSString stringWithFormat:@"%s/sk/code", home]
              exts:@[@"jar"]];

    // 2. Stage cacio JARs
    progress(@"Staging cacio AWT bridge…");
    NSString *cacioSrc = [bundlePath stringByAppendingPathComponent:@"libs_cacio"];
    NSString *cacioDst = [NSString stringWithFormat:@"%s/cacio", home];
    [self stageDir:cacioSrc toDir:cacioDst exts:@[@"jar"]];

    // 3. Stage frenchpress
    progress(@"Staging frenchpress…");
    NSString *fpSrc = [bundlePath stringByAppendingPathComponent:@"libs/frenchpress.jar"];
    NSString *fpDst = [NSString stringWithFormat:@"%s/frenchpress/frenchpress.jar", home];
    [fm createDirectoryAtPath:[fpDst stringByDeletingLastPathComponent]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:nil];
    if ([fm fileExistsAtPath:fpSrc] && ![self staged:fpDst matchesSource:fpSrc]) {
        [fm removeItemAtPath:fpDst error:nil];
        [fm copyItemAtPath:fpSrc toPath:fpDst error:nil];
    }

    // 4. Stage LWJGL module JARs
    progress(@"Staging LWJGL…");
    NSString *lwjglSrc = [bundlePath stringByAppendingPathComponent:@"libs_lwjgl"];
    NSString *lwjglDst = [NSString stringWithFormat:@"%s/lwjgl/jars", home];
    [self stageDir:lwjglSrc toDir:lwjglDst exts:@[@"jar"]];
}

/// Files up to this size are compared by content, larger ones by size and modification date.
static const unsigned long long kContentCompareLimit = 1024 * 1024;

/// @return YES when the staged copy is byte-for-byte current with the bundle's.
+ (BOOL)staged:(NSString *)dst matchesSource:(NSString *)src {
    NSDictionary *dstAttrs = [fm attributesOfItemAtPath:dst error:nil];
    if (!dstAttrs) return NO;
    NSDictionary *srcAttrs = [fm attributesOfItemAtPath:src error:nil];
    if (!srcAttrs) return NO;
    unsigned long long size = [srcAttrs[NSFileSize] unsignedLongLongValue];
    if ([dstAttrs[NSFileSize] unsignedLongLongValue] != size) return NO;
    // Small jars are compared byte for byte: native-coupled (the app registers JNI methods the jar must have), a
    // rebuild can keep its size, and bundle mtimes can be reset by a reproducible build or re-signed IPA.
    if (size <= kContentCompareLimit) return [fm contentsEqualAtPath:dst andPath:src];
    // Equal, not newer-or-equal: a downgrade (or any build that preserves timestamps)
    // must still replace what is staged, and bundle mtimes move with every build anyway.
    NSDate *srcDate = srcAttrs[NSFileModificationDate];
    NSDate *dstDate = dstAttrs[NSFileModificationDate];
    return srcDate && dstDate && [dstDate compare:srcDate] == NSOrderedSame;
}

+ (void)stageDir:(NSString *)srcDir toDir:(NSString *)dstDir exts:(NSArray<NSString *> *)exts {
    if (![fm fileExistsAtPath:srcDir]) {
        NSLog(@"[SKInstaller] Source dir missing: %@", srcDir);
        return;
    }

    [fm createDirectoryAtPath:dstDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSArray *files = [fm contentsOfDirectoryAtPath:srcDir error:nil];
    for (NSString *file in files) {
        BOOL match = (exts == nil);
        for (NSString *ext in exts) {
            if ([file hasSuffix:[@"." stringByAppendingString:ext]]) {
                match = YES;
                break;
            }
        }
        if (!match) continue;

        NSString *src = [srcDir stringByAppendingPathComponent:file];
        NSString *dst = [dstDir stringByAppendingPathComponent:file];
        // Against the bundle copy, not a build stamp: an update that rebuilt a jar without moving the version marker
        // would serve the stale one.
        if ([self staged:dst matchesSource:src]) continue;
        [fm removeItemAtPath:dst error:nil];
        NSError *error;
        [fm copyItemAtPath:src toPath:dst error:&error];
        if (error) {
            NSLog(@"[SKInstaller] Failed to stage %@: %@", file, error.localizedDescription);
        } else {
            NSLog(@"[SKInstaller] Staged %@", file);
        }
    }
}

static atomic_bool skManifestOffline;

+ (BOOL)failedOffline {
    return atomic_load(&skManifestOffline);
}

+ (BOOL)downloadManifest:(NSString *)destPath {
    NSURL *url = [NSURL URLWithString:SK_MANIFEST_URL];
    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:30];

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *resultData = nil;
    __block NSError *resultError = nil;
    __block NSInteger statusCode = 0;

    NSURLSessionDataTask *task =
        [NSURLSession.sharedSession dataTaskWithRequest:request
                                      completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                        resultData = data;
                                        resultError = error;
                                        if ([response isKindOfClass:NSHTTPURLResponse.class]) {
                                            statusCode = ((NSHTTPURLResponse *)response).statusCode;
                                        }
                                        dispatch_semaphore_signal(sem);
                                      }];
    [task resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    atomic_store(&skManifestOffline, [resultError.domain isEqualToString:NSURLErrorDomain]);

    if (resultError || statusCode < 200 || statusCode >= 300) {
        NSLog(@"[SKInstaller] Manifest download failed: %@ (HTTP %ld)", resultError.localizedDescription,
              (long)statusCode);
        return NO;
    }

    // A captive portal's page must not replace a usable manifest.
    if (![[[NSString alloc] initWithData:resultData encoding:NSUTF8StringEncoding] containsString:@"appbase"]) return NO;

    [resultData writeToFile:destPath atomically:YES];
    NSLog(@"[SKInstaller] Fetched getdown.txt (%lu bytes)", (unsigned long)resultData.length);
    return YES;
}

+ (NSString *)credFilePath {
    const char *home = getenv("SKAPSULE_USER_HOME");
    if (!home) return @"";
    return [NSString stringWithFormat:@"%s/.local/share/frenchpress/steam.creds", home];
}

+ (void)clearSteamLogin {
    const char *home = getenv("SKAPSULE_USER_HOME");
    if (!home) return;
    NSString *cred = self.credFilePath;
    // The AES key that seals the token sits in frenchpress's own prefs node; leaving it behind outlives the sign-out.
    for (NSString *path in @[
             cred, [cred stringByAppendingString:@".tmp"],
             [NSString stringWithFormat:@"%s/.userPrefs/.java/.userPrefs/co/frenchpress", home]
         ]) {
        [fm removeItemAtPath:path error:nil];
    }
}

@end
