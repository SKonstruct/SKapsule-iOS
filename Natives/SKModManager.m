#import "SKModManager.h"
#import <CommonCrypto/CommonDigest.h>
#import <UIKit/UIKit.h>
#import "SKInstaller.h"
#import "SKModOrder.h"
#import "SKModsState.h"
#import "SKZipUtils.h"

/** Lowercased, compared case-insensitively as KnightLauncher does; mirrors its ModManager.FILTER_LIST (configs that
 * often collide with game updates). */
static NSSet<NSString *> *SKModFilteredFiles(void) {
    static NSSet<NSString *> *files;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      NSArray *protectedFiles = @[
          @"config/accessory.dat",
          @"config/accessory.xml",
          @"config/actor.dat",
          @"config/actor.xml",
          @"config/area.dat",
          @"config/area.xml",
          @"config/attack.dat",
          @"config/attack.xml",
          @"config/battle_sprite.dat",
          @"config/battle_sprite.xml",
          @"config/behavior.dat",
          @"config/behavior.xml",
          @"config/catalog.dat",
          @"config/catalog.xml",
          @"config/conversation.dat",
          @"config/conversation.xml",
          @"config/cursor.dat",
          @"config/cursor.xml",
          @"config/depot_catalog.dat",
          @"config/depot_catalog.xml",
          @"config/depth_scale.dat",
          @"config/depth_scale.xml",
          @"config/description.dat",
          @"config/description.xml",
          @"config/effect.dat",
          @"config/effect.xml",
          @"config/emote.dat",
          @"config/emote.xml",
          @"config/event.dat",
          @"config/event.xml",
          @"config/fire_action.dat",
          @"config/fire_action.xml",
          @"config/font.dat",
          @"config/font.xml",
          @"config/forge_property.dat",
          @"config/forge_property.xml",
          @"config/gift.dat",
          @"config/gift.xml",
          @"config/ground.dat",
          @"config/ground.xml",
          @"config/harness.dat",
          @"config/harness.xml",
          @"config/interact.dat",
          @"config/interact.xml",
          @"config/interface_script.dat",
          @"config/interface_script.xml",
          @"config/item.dat",
          @"config/item.xml",
          @"config/item_depth_weight.dat",
          @"config/item_depth_weight.xml",
          @"config/item_property.dat",
          @"config/item_property.xml",
          @"config/level_table.dat",
          @"config/level_table.xml",
          @"config/material.dat",
          @"config/material.xml",
          @"config/mission.dat",
          @"config/mission.xml",
          @"config/mission_group.dat",
          @"config/mission_group.xml",
          @"config/mission_property.dat",
          @"config/mission_property.xml",
          @"config/parameterized_handler.dat",
          @"config/parameterized_handler.xml",
          @"config/path.dat",
          @"config/path.xml",
          @"config/placeable.dat",
          @"config/placeable.xml",
          @"config/recipe.dat",
          @"config/recipe.xml",
          @"config/recipe_property.dat",
          @"config/recipe_property.xml",
          @"config/render_effect.dat",
          @"config/render_effect.xml",
          @"config/render_queue.dat",
          @"config/render_queue.xml",
          @"config/render_scheme.dat",
          @"config/render_scheme.xml",
          @"config/scene_global.dat",
          @"config/scene_global.xml",
          @"config/shader.dat",
          @"config/shader.xml",
          @"config/sounder.dat",
          @"config/sounder.xml",
          @"config/spawn_table.dat",
          @"config/spawn_table.xml",
          @"config/status_condition.dat",
          @"config/status_condition.xml",
          @"config/style.dat",
          @"config/style.xml",
          @"config/texture.dat",
          @"config/texture.xml",
          @"config/tile.dat",
          @"config/tile.xml",
          @"config/tile_replacement.dat",
          @"config/tile_replacement.xml",
          @"config/uplink.dat",
          @"config/uplink.xml",
          @"config/variant.dat",
          @"config/variant.xml",
          @"config/variant_table.dat",
          @"config/variant_table.xml",
          @"config/wall.dat",
          @"config/wall.xml",
      ];
      files = [NSSet setWithArray:protectedFiles];
    });
    return files;
}

/**
 * What SKModOrder ranks by. A modpack sums its inner mods (top-level `.zip` entries); a plain mod reads only entry
 * names (the filter rejects every entry, so nothing is inflated); an unreadable mod counts 0, sorts last and fails on
 * its own.
 */
static NSInteger SKModFilesChanged(NSString *modPath, NSSet<NSString *> *protectedFiles) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    BOOL (^collect)(NSString *) = ^BOOL(NSString *name) {
      [names addObject:name];
      return NO;
    };
    BOOL (^never)(NSString *, NSData *) = ^BOOL(NSString *name, NSData *data) { return YES; };
    if (![SKModsStore isModpack:modPath]) {
        if (![SKZipUtils enumerateZip:modPath matching:collect usingBlock:never]) return 0;
        return [SKModOrder filesWrittenInEntryNames:names protectedFiles:protectedFiles];
    }

    __block NSInteger total = 0;
    BOOL ok = [SKZipUtils enumerateZip:modPath
        matching:^BOOL(NSString *name) { return ![name containsString:@"/"] && [name hasSuffix:@".zip"]; }
        usingBlock:^BOOL(NSString *name, NSData *inner) {
          NSString *tmp = [NSTemporaryDirectory()
              stringByAppendingPathComponent:[NSString stringWithFormat:@"order-%@.zip", NSUUID.UUID.UUIDString]];
          if ([inner writeToFile:tmp atomically:NO]) {
              NSMutableArray<NSString *> *innerNames = [NSMutableArray array];
              if ([SKZipUtils enumerateZip:tmp
                                  matching:^BOOL(NSString *n) {
                                    [innerNames addObject:n];
                                    return NO;
                                  }
                                usingBlock:never]) {
                  total += [SKModOrder filesWrittenInEntryNames:innerNames protectedFiles:protectedFiles];
              }
              [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
          }
          return YES;
        }];
    return ok ? total : 0;
}

/// `key = value` lines, as getdown writes getdown.txt and digest2.txt.
static NSDictionary<NSString *, NSString *> *SKReadGetdown(NSString *path) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSCharacterSet *ws = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSRange eq = [line rangeOfString:@" = "];
        if (eq.location == NSNotFound || eq.location == 0 || [line hasPrefix:@"#"]) continue;
        out[[[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:ws]] =
            [[line substringFromIndex:NSMaxRange(eq)] stringByTrimmingCharactersInSet:ws];
    }
    return out;
}

/// Empties rsrc/ down to the bundles the game itself ships (`rsrc/<name>` in digest2.txt) and their `.jarv` validation
/// markers. A jar a mod planted there would otherwise be unpacked unfiltered on every apply and survive Remove Mods.
/// With no bundle listed (a damaged install) every archive stays.
static void SKPurgeResourceDir(NSString *rsrcDir, NSString *skPath) {
    NSFileManager *fm = NSFileManager.defaultManager;
    // Outlives a killed process, which +[SKInstaller repairUnpackedResources] reads as a half-unpacked rsrc/.
    [fm createFileAtPath:[skPath stringByAppendingPathComponent:SKRsrcRebuildingMarker] contents:nil attributes:nil];
    NSMutableSet<NSString *> *bundles = [NSMutableSet set];
    BOOL listsJar = NO;
    for (NSString *key in SKReadGetdown([skPath stringByAppendingPathComponent:@"digest2.txt"])) {
        if (![key hasPrefix:@"rsrc/"]) continue;
        NSString *name = [key substringFromIndex:5];
        if ([name containsString:@"/"]) continue;
        [bundles addObject:name];
        if ([name hasSuffix:@".jar"]) listsJar = YES;
    }
    for (NSString *file in [fm contentsOfDirectoryAtPath:rsrcDir error:nil]) {
        NSString *extension = file.pathExtension.lowercaseString;
        BOOL isArchive = [extension isEqualToString:@"jar"] || [extension isEqualToString:@"zip"] ||
                         [extension isEqualToString:@"jarv"];
        NSString *bundleName = [extension isEqualToString:@"jarv"] ? [file substringToIndex:file.length - 1] : file;
        BOOL isDir = NO;
        [fm fileExistsAtPath:[rsrcDir stringByAppendingPathComponent:file] isDirectory:&isDir];
        if (isArchive && !isDir && (!listsJar || [bundles containsObject:bundleName])) continue;
        [fm removeItemAtPath:[rsrcDir stringByAppendingPathComponent:file] error:nil];
    }
}

/** Getdown's v2 digest: SHA-256 over entry contents in name order, independent of how the archive was written;
 * directories add no bytes. */
static NSString *SKGetdownDigest(NSString *jarPath) {
    __block CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    BOOL ok = [SKZipUtils enumerateZip:jarPath
                sortedByNameUsingBlock:^BOOL(NSString *name, NSData *data) {
                  CC_SHA256_Update(&ctx, data.bytes, (CC_LONG)data.length);
                  return YES;
                }];
    if (!ok) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

/// Code 8: the game has not been launched yet, so there is nothing to restore. The user needs to
/// launch once; it is not a failure to report.
static NSError *SKRestoreFailure(NSString *message) {
    BOOL notInstalled = [message hasPrefix:@"No digest for"];
    return [NSError errorWithDomain:@"SKModManagerDomain"
                               code:notInstalled ? 8 : 7
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

/**
 * Class and locale mods merge here, and merging into last run's output keeps changes from removed mods (as
 * KnightLauncher). "The game's own" matches the install's digest2.txt; a mismatch is re-fetched and swapped in only
 * once it matches, so the host cannot hand us anything else. Untouched jars need no network. Call off the main queue
 * (it may block on the download).
 *
 * @return nil on success, otherwise a message for the user.
 */
static NSString *SKRestorePristineCodeJars(NSString *skPath) {
    NSDictionary *digests = SKReadGetdown([skPath stringByAppendingPathComponent:@"digest2.txt"]);
    NSDictionary *getdown = SKReadGetdown([skPath stringByAppendingPathComponent:@"getdown.txt"]);
    for (NSString *name in @[@"config.jar", @"projectx-config.jar"]) {
        NSString *path = [@"code" stringByAppendingPathComponent:name];
        NSString *expected = digests[path];
        if (!expected)
            return [NSString stringWithFormat:@"No digest for %@; launch the game once, then try again.", path];
        NSString *jar = [skPath stringByAppendingPathComponent:path];
        NSString *pristine = [jar stringByAppendingString:@".pristine"];
        NSFileManager *fm = NSFileManager.defaultManager;
        // Keep a verified copy before mods touch the jar, so later applies and removes can
        // restore it offline; the download below is only the fallback.
        if ([SKGetdownDigest(jar) isEqualToString:expected]) {
            if (![SKGetdownDigest(pristine) isEqualToString:expected]) {
                [fm removeItemAtPath:pristine error:nil];
                [fm copyItemAtPath:jar toPath:pristine error:nil];
            }
            continue;
        }
        if ([SKGetdownDigest(pristine) isEqualToString:expected]) {
            [fm removeItemAtPath:jar error:nil];
            if ([fm copyItemAtPath:pristine toPath:jar error:nil]) continue;
            return [NSString stringWithFormat:@"Couldn't replace %@.", path];
        }

        NSString *version = getdown[@"version"], *appbase = getdown[@"appbase"];
        if (!version || !appbase) return [NSString stringWithFormat:@"Can't find the game server to restore %@.", path];
        NSString *base = [appbase stringByReplacingOccurrencesOfString:@"%VERSION%" withString:version];
        if ([base hasPrefix:@"http://"]) base = [@"https://" stringByAppendingString:[base substringFromIndex:7]];
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/%@", base, path]];

        __block NSData *data = nil;
        __block NSInteger status = 0;
        NSObject *dataLock = [NSObject new];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        NSURLRequest *request = [NSURLRequest requestWithURL:url
                                                 cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                             timeoutInterval:30];
        NSURLSessionDataTask *task =
            [NSURLSession.sharedSession dataTaskWithRequest:request
                                          completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
                                            BOOL ok = !error && [response isKindOfClass:NSHTTPURLResponse.class] &&
                                                      ((NSHTTPURLResponse *)response).statusCode == 200;
                                            @synchronized(dataLock) {
                                                data = ok ? body : nil;
                                                if ([response isKindOfClass:NSHTTPURLResponse.class])
                                                    status = ((NSHTTPURLResponse *)response).statusCode;
                                            }
                                            dispatch_semaphore_signal(done);
                                          }];
        [task resume];
        // The request's own timeout only covers idle time; bound the whole transfer too.
        BOOL timedOut = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC)) != 0;
        if (timedOut) [task cancel];
        NSData *fetched = nil;
        NSInteger code = 0;
        @synchronized(dataLock) {
            fetched = timedOut ? nil : data;
            code = status;
        }
        // The server drops old versions' files, so only an outdated install gets these.
        if (code == 403 || code == 404) return @"Your game is out of date. Launch it once to update, then try again.";
        if (!fetched)
            return [NSString stringWithFormat:@"Couldn't download the original %@. Check your connection.", path];

        NSString *tmp = [jar stringByAppendingString:@".download"];
        [fetched writeToFile:tmp atomically:YES];
        BOOL verified = [SKGetdownDigest(tmp) isEqualToString:expected];
        if (verified) {
            [NSFileManager.defaultManager removeItemAtPath:pristine error:nil];
            [NSFileManager.defaultManager copyItemAtPath:tmp toPath:pristine error:nil];
        }
        BOOL replaced = verified && rename(tmp.fileSystemRepresentation, jar.fileSystemRepresentation) == 0;
        [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
        if (!verified) return [NSString stringWithFormat:@"The original %@ failed verification.", path];
        if (!replaced) return [NSString stringWithFormat:@"Couldn't replace %@.", path];
        NSLog(@"[SKModManager] Restored original %@", path);
    }
    return nil;
}

/// Keeps the app running for a few seconds after a backgrounding, so an apply or remove is not
/// killed halfway through rewriting the game's files. The returned block ends the task; call it once.
static dispatch_block_t SKBeginBackgroundWork(NSString *name) {
    NSObject *lock = [NSObject new];
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    dispatch_block_t end = ^{
      @synchronized(lock) {
          if (task == UIBackgroundTaskInvalid) return;
          [UIApplication.sharedApplication endBackgroundTask:task];
          task = UIBackgroundTaskInvalid;
      }
    };
    task = [UIApplication.sharedApplication beginBackgroundTaskWithName:name expirationHandler:end];
    return end;
}

/// mod.json is third-party input: each value is type-checked and anything off-type is ignored.
/// Reads the top-level object, or its `mod` object when there is one.
static void SKParseModMeta(NSDictionary *json, NSString *fallbackName, NSString **name, NSString **type,
                           NSString **pxVersion, NSDictionary **locale) {
    *name = fallbackName;
    *type = nil;
    *pxVersion = nil;
    *locale = nil;
    if (![json isKindOfClass:NSDictionary.class]) return;
    id mod = json[@"mod"];
    NSDictionary *obj = [mod isKindOfClass:NSDictionary.class] ? mod : json;
    id v = obj[@"name"];
    if ([v isKindOfClass:NSString.class] && [v length] > 0) *name = v;
    v = obj[@"type"];
    if ([v isKindOfClass:NSString.class]) *type = v;
    v = obj[@"pxVersion"];
    if ([v isKindOfClass:NSString.class]) *pxVersion = v;
    v = obj[@"locale"];
    if ([v isKindOfClass:NSDictionary.class]) *locale = v;
}

/// Folds a mod's `locale` ({bundle: {key: value}}) into the running total, dropping off-type entries.
static void SKMergeLocale(NSMutableDictionary<NSString *, NSMutableDictionary *> *total, NSDictionary *locale) {
    for (id bundle in locale) {
        id changes = locale[bundle];
        if (![bundle isKindOfClass:NSString.class] || ![changes isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *merged = total[bundle];
        if (!merged) {
            merged = [NSMutableDictionary dictionary];
            total[bundle] = merged;
        }
        for (id key in changes) {
            id value = changes[key];
            if ([key isKindOfClass:NSString.class] && [value isKindOfClass:NSString.class]) merged[key] = value;
        }
    }
}

/// Moves `replacement` over `path`, keeping `path` if anything fails.
static BOOL SKReplaceFile(NSFileManager *fm, NSString *path, NSString *replacement, NSString *backup) {
    [fm removeItemAtPath:backup error:nil];
    if (![fm moveItemAtPath:path toPath:backup error:nil]) return NO;
    if ([fm moveItemAtPath:replacement toPath:path error:nil]) {
        [fm removeItemAtPath:backup error:nil];
        return YES;
    }
    [fm moveItemAtPath:backup toPath:path error:nil];
    return NO;
}

/// A name from the remote listing or the sync manifest: one visible path component.
static BOOL SKValidModFileName(id name) {
    return [name isKindOfClass:NSString.class] && [name length] > 0 && ![name hasPrefix:@"."] &&
           [name rangeOfString:@"/"].location == NSNotFound && [name rangeOfString:@"\\"].location == NSNotFound;
}

/// The only place mod files come from; the listing's own sha, not the host, is what is trusted.
static NSURL *SKModDownloadURL(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSURL *url = [NSURL URLWithString:value];
    if (![url.scheme.lowercaseString isEqualToString:@"https"] ||
        ![url.host.lowercaseString isEqualToString:@"raw.githubusercontent.com"]) {
        return nil;
    }
    return url;
}

/// Downloads to a temp file beside `destPath`, and only renames it into place once its git blob
/// SHA matches `expectedSha`. Blocks. @return nil on success, otherwise why not.
static NSString *SKDownloadVerified(NSURL *url, NSString *destPath, NSString *expectedSha) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *tmp = [destPath stringByAppendingString:@".download"];
    [fm removeItemAtPath:tmp error:nil];

    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:60];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSInteger status = 0;
    __block NSError *error = nil;
    __block BOOL stored = NO;
    NSURLSessionDownloadTask *task = [NSURLSession.sharedSession
        downloadTaskWithRequest:request
              completionHandler:^(NSURL *location, NSURLResponse *response, NSError *err) {
                error = err;
                if ([response isKindOfClass:NSHTTPURLResponse.class])
                    status = ((NSHTTPURLResponse *)response).statusCode;
                // The system deletes `location` when this returns.
                if (!err && status == 200 && location) {
                    stored = [fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:tmp] error:nil];
                }
                dispatch_semaphore_signal(done);
              }];
    [task resume];
    // The request's own timeout only covers idle time; bound the whole transfer too.
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_SEC)) != 0) {
        [task cancel];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC));
        [fm removeItemAtPath:tmp error:nil];
        return @"timed out";
    }
    if (error) return error.localizedDescription;
    if (status != 200) return [NSString stringWithFormat:@"HTTP %ld", (long)status];
    if (!stored) return @"couldn't store the download";

    NSString *sha = [SKZipUtils calculateGitBlobShaOfFile:tmp];
    if (![sha isEqualToString:expectedSha.lowercaseString]) {
        [fm removeItemAtPath:tmp error:nil];
        return @"failed verification";
    }
    if (rename(tmp.fileSystemRepresentation, destPath.fileSystemRepresentation) != 0) {
        [fm removeItemAtPath:tmp error:nil];
        return @"couldn't move into place";
    }
    return nil;
}

@implementation SKModSyncReport
@end

@implementation SKModManager

+ (void)preservePristineCodeJarNamed:(NSString *)name {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    if (!homeEnv) return;
    NSString *skPath = [[NSString stringWithUTF8String:homeEnv] stringByAppendingPathComponent:@"sk"];
    NSString *expected =
        SKReadGetdown([skPath stringByAppendingPathComponent:@"digest2.txt"])[[@"code/" stringByAppendingString:name]];
    if (!expected) return;
    NSString *jar = [skPath stringByAppendingPathComponent:[@"code/" stringByAppendingString:name]];
    NSString *pristine = [jar stringByAppendingString:@".pristine"];
    if ([SKGetdownDigest(jar) isEqualToString:expected] && ![SKGetdownDigest(pristine) isEqualToString:expected]) {
        [NSFileManager.defaultManager removeItemAtPath:pristine error:nil];
        [NSFileManager.defaultManager copyItemAtPath:jar toPath:pristine error:nil];
    }
}

static NSString *const kSyncModsKey = @"mods_sync_mods";
static NSString *const kSyncJarsKey = @"mods_sync_jars";

/// "name:size:seconds" for each path, joined, nothing for a missing one. Attributes only, no file is read.
static NSString *SKFingerprint(NSString *dir, NSArray<NSString *> *names) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *name in [names sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];
        if (!attrs) continue;
        [parts addObject:[NSString stringWithFormat:@"%@:%llu:%.0f", name, attrs.fileSize,
                                                    [attrs.fileModificationDate timeIntervalSince1970]]];
    }
    return [parts componentsJoinedByString:@"|"];
}

static NSString *SKSkPath(void) {
    const char *home = getenv("SKAPSULE_HOME");
    return home ? [[NSString stringWithUTF8String:home] stringByAppendingPathComponent:@"sk"] : nil;
}

static NSString *SKModsFingerprint(void) {
    NSString *dir = [SKSkPath() stringByAppendingPathComponent:@"mods"];
    NSMutableArray *enabled = [[SKModsStore modFileNamesInDirectory:dir] mutableCopy];
    SKModsState *state = [SKModsStore readFromDirectory:dir error:nil];
    if (state) [enabled filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *n, id b) { return ![state.disabled containsObject:n]; }]];
    NSString *files = SKFingerprint(dir, enabled);
    if (files.length == 0) return @"";
    // A damaged state file reads as every mod plus "?", so fixing it re-applies.
    NSString *stamp = [SKModsStore orderStampForDirectory:dir];
    return stamp.length ? [files stringByAppendingFormat:@"#%@", stamp] : files;
}

/// The game's own file list and digests: they change when the game updates, which puts its jars back. The jars
/// themselves are no use here, a private-server choice rewrites config.jar after every apply.
static NSString *SKJarsFingerprint(void) {
    NSData *digest = [NSData dataWithContentsOfFile:[SKSkPath() stringByAppendingPathComponent:@"digest2.txt"]];
    if (!digest) return @"";
    unsigned char sha[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(digest.bytes, (CC_LONG)digest.length, sha);
    NSMutableString *hex = [NSMutableString stringWithCapacity:2 * CC_SHA1_DIGEST_LENGTH];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", sha[i]];
    return hex;
}

+ (instancetype)sharedManager {
    static SKModManager *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ sharedInstance = [[self alloc] init]; });
    return sharedInstance;
}

- (SKModSyncAction)pendingSyncAction {
    NSString *sk = SKSkPath();
    if (!sk) return SKModSyncNone;
    BOOL installed = [NSFileManager.defaultManager fileExistsAtPath:[sk stringByAppendingPathComponent:@"rsrc"]];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    return SKModSyncDecide(installed, SKModsFingerprint(), SKJarsFingerprint(), [d stringForKey:kSyncModsKey],
                           [d stringForKey:kSyncJarsKey]);
}

- (NSString *)syncKey {
    return [SKModsFingerprint() stringByAppendingFormat:@"#%@", SKJarsFingerprint()];
}

/// What was just applied or restored, so the same folder is not applied again.
- (void)recordSync {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setObject:SKModsFingerprint() forKey:kSyncModsKey];
    [d setObject:SKJarsFingerprint() forKey:kSyncJarsKey];
}

- (void)checkModpackStatusWithCompletion:(void (^)(SKModPackStatus *_Nullable status))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      SKModPackStatus *status = [self readModpackStatus];
      dispatch_async(dispatch_get_main_queue(), ^{
        if (status) self.modpackStatus = status;
        completion(status);
      });
    });
}

/// Nil when the listing could not be read (no home, offline, rate-limited, an empty or odd answer).
- (SKModPackStatus *)readModpackStatus {
    const char *homeEnv = getenv("SKAPSULE_HOME");
    if (!homeEnv) return nil;
    NSString *modsPath = [[NSString stringWithUTF8String:homeEnv] stringByAppendingPathComponent:@"sk/mods"];

    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/SirDank/Spiral-Knights-Modpack/contents/mods"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:15];
    [request setValue:@"SKapsule-Launcher-iOS" forHTTPHeaderField:@"User-Agent"];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *data = nil;
    __block NSInteger statusCode = 0;
    [[NSURLSession.sharedSession dataTaskWithRequest:request
                                   completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
                                     data = err ? nil : d;
                                     if ([resp isKindOfClass:NSHTTPURLResponse.class]) {
                                         statusCode = ((NSHTTPURLResponse *)resp).statusCode;
                                     }
                                     dispatch_semaphore_signal(sem);
                                   }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    self.modpackCheckLimited = (statusCode == 403 || statusCode == 429);
    if (!data || statusCode != 200) return nil;

    NSArray *listing = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![listing isKindOfClass:NSArray.class]) return nil;
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSDictionary *> *byName = [NSMutableDictionary dictionary];
    for (id file in listing) {
        if (![file isKindOfClass:NSDictionary.class] || ![file[@"type"] isEqual:@"file"] ||
            !SKValidModFileName(file[@"name"])) {
            continue;
        }
        [names addObject:file[@"name"]];
        byName[file[@"name"]] = file;
    }
    if (names.count == 0) return nil;

    NSMutableSet<NSString *> *synced = [NSMutableSet set];
    for (id name in [NSUserDefaults.standardUserDefaults arrayForKey:@"mod_sync_files"]) {
        if (SKValidModFileName(name)) [synced addObject:name];
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *known = [NSMutableArray array];
    for (NSString *name in names) if ([SKModsStore isModFileName:name]) [known addObject:name];
    [NSUserDefaults.standardUserDefaults setObject:[known sortedArrayUsingSelector:@selector(compare:)] forKey:@"mods_pack_names"];
    return [SKModPackStatus statusForRemoteNames:names
        synced:synced
        exists:^BOOL(NSString *name) { return [fm fileExistsAtPath:[modsPath stringByAppendingPathComponent:name]]; }
        isCurrent:^BOOL(NSString *name) {
          NSDictionary *mod = byName[name];
          id shaValue = mod[@"sha"];
          NSString *sha = [shaValue isKindOfClass:NSString.class] && [shaValue length] == 40 ? shaValue : nil;
          NSString *path = [modsPath stringByAppendingPathComponent:name];
          if (!sha || ![fm fileExistsAtPath:path]) return NO;
          // A size that differs from the listing's is out of date without reading the file.
          id size = mod[@"size"];
          if ([size isKindOfClass:NSNumber.class] &&
              [fm attributesOfItemAtPath:path error:nil].fileSize != [size unsignedLongLongValue]) {
              return NO;
          }
          return [[SKZipUtils calculateGitBlobShaOfFile:path] isEqualToString:sha.lowercaseString];
        }];
}

+ (NSSet<NSString *> *)protectedFiles {
    return SKModFilteredFiles();
}

+ (NSSet<NSString *> *)syncedFileNames {
    NSMutableSet *out = [NSMutableSet set];
    for (id name in [NSUserDefaults.standardUserDefaults arrayForKey:@"mod_sync_files"]) {
        if (SKValidModFileName(name) && [SKModsStore isModFileName:name]) [out addObject:name];
    }
    return out;
}

/// The pack's file names from the last check, claimed or not: only the "SirDank's Modpack" preset uses them, never a delete.
+ (NSSet<NSString *> *)packFileNames {
    NSMutableSet *out = [[self syncedFileNames] mutableCopy];
    for (id name in [NSUserDefaults.standardUserDefaults arrayForKey:@"mods_pack_names"]) {
        if (SKValidModFileName(name) && [SKModsStore isModFileName:name]) [out addObject:name];
    }
    return out;
}

+ (NSString *)gameVersion {
    NSString *text = [NSString stringWithContentsOfFile:[SKSkPath() stringByAppendingPathComponent:@"getdown.txt"]
                                               encoding:NSUTF8StringEncoding error:nil];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@"version = "]) {
            return [[line substringFromIndex:@"version = ".length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
    }
    return nil;
}

+ (NSString *)modsDirectory {
    return [SKSkPath() stringByAppendingPathComponent:@"mods"];
}

- (void)syncModpackWithProgress:(void (^)(NSInteger current, NSInteger total))progress
                         cancel:(BOOL (^)(void))cancel
                     completion:(void (^)(SKModSyncReport *_Nullable report, NSError *_Nullable error))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      void (^fail)(NSInteger, NSString *) = ^(NSInteger code, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
          completion(nil, [NSError errorWithDomain:@"SKModManagerDomain" code:code userInfo:@{NSLocalizedDescriptionKey: message}]);
        });
      };
      if (!getenv("SKAPSULE_HOME")) return fail(1, @"SKapsule home directory is not set.");
      NSString *modsPath = [SKModManager modsDirectory];
      [NSFileManager.defaultManager createDirectoryAtPath:modsPath withIntermediateDirectories:YES attributes:nil error:nil];

      NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/SirDank/Spiral-Knights-Modpack/contents/mods"];
      NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                         timeoutInterval:30];
      [request setValue:@"SKapsule-Launcher-iOS" forHTTPHeaderField:@"User-Agent"];
      dispatch_semaphore_t sem = dispatch_semaphore_create(0);
      __block NSData *data = nil;
      __block NSError *error = nil;
      __block NSInteger statusCode = 0;
      [[NSURLSession.sharedSession dataTaskWithRequest:request
                                     completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
                                       data = d;
                                       error = err;
                                       if ([resp isKindOfClass:NSHTTPURLResponse.class]) statusCode = ((NSHTTPURLResponse *)resp).statusCode;
                                       dispatch_semaphore_signal(sem);
                                     }] resume];
      dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
      if (statusCode == 403 || statusCode == 429) return fail(13, @"GitHub is limiting requests from this connection. Try again in an hour.");
      if (error || !data || statusCode != 200) {
          dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, error ?: [NSError errorWithDomain:@"SKModManagerDomain" code:2
                                                     userInfo:@{NSLocalizedDescriptionKey: @"Failed to connect to GitHub. Check your internet connection."}]);
          });
          return;
      }
      NSArray *remoteFiles = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
      if (![remoteFiles isKindOfClass:NSArray.class] || remoteFiles.count == 0) return fail(3, @"No mods found in the repository.");

      NSMutableArray *modsToSync = [NSMutableArray array];
      NSMutableSet *remoteNames = [NSMutableSet set];
      for (id file in remoteFiles) {
          if (![file isKindOfClass:NSDictionary.class] || ![file[@"type"] isEqual:@"file"] || !SKValidModFileName(file[@"name"])) continue;
          [modsToSync addObject:file];
          [remoteNames addObject:file[@"name"]];
      }

      // Only files an earlier sync wrote are ever removed or kept as the pack's: the folder also holds the player's own mods.
      NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
      NSSet<NSString *> *tracked = [SKModManager syncedFileNames];
      NSFileManager *fm = NSFileManager.defaultManager;
      NSMutableSet *synced = [NSMutableSet set];
      SKModSyncReport *report = [[SKModSyncReport alloc] init];
      NSMutableArray<NSString *> *failed = [NSMutableArray array];
      NSInteger total = modsToSync.count, downloaded = 0, skipped = 0, deleted = 0;
      BOOL cancelled = NO;

      for (NSInteger i = 0; i < total; i++) {
          if (cancel && cancel()) {
              cancelled = YES;
              break;
          }
          NSDictionary *mod = modsToSync[i];
          NSString *name = mod[@"name"];
          id shaValue = mod[@"sha"];
          NSString *remoteSha = [shaValue isKindOfClass:NSString.class] && [shaValue length] == 40 ? shaValue : nil;
          NSString *destPath = [modsPath stringByAppendingPathComponent:name];
          dispatch_async(dispatch_get_main_queue(), ^{ progress(i + 1, total); });

          NSURL *downloadURL = SKModDownloadURL(mod[@"download_url"]);
          if (!remoteSha || !downloadURL) {
              [failed addObject:[name stringByAppendingString:@": no usable checksum or download address"]];
              continue;
          }
          if ([fm fileExistsAtPath:destPath] && [[SKZipUtils calculateGitBlobShaOfFile:destPath] isEqualToString:remoteSha.lowercaseString]) {
              skipped++;
              // A matching file counts as the pack's only if an earlier sync wrote it: it may be the player's own.
              if ([tracked containsObject:name]) [synced addObject:name];
              continue;
          }
          NSString *why = SKDownloadVerified(downloadURL, destPath, remoteSha);
          if (why) {
              [failed addObject:[NSString stringWithFormat:@"%@: %@", name, why]];
          } else {
              downloaded++;
              [synced addObject:name];
          }
      }

      NSMutableSet *manifest = [NSMutableSet set];
      if (cancelled) {
          // Stopped: nothing is deleted and earlier claims stay.
          [manifest unionSet:tracked];
          [manifest unionSet:synced];
      } else {
          for (NSString *name in tracked) {
              if ([remoteNames containsObject:name]) {
                  [manifest addObject:name];
                  continue;
              }
              if ([fm removeItemAtPath:[modsPath stringByAppendingPathComponent:name] error:nil]) deleted++;
              else [manifest addObject:name];
          }
          [manifest unionSet:synced];
      }
      [defaults setObject:[manifest.allObjects sortedArrayUsingSelector:@selector(compare:)] forKey:@"mod_sync_files"];

      report.downloaded = downloaded;
      report.skipped = skipped;
      report.deleted = deleted;
      report.failed = failed;
      report.cancelled = cancelled;
      dispatch_async(dispatch_get_main_queue(), ^{
        if (failed.count == 0 && !cancelled) self.modpackStatus = [SKModPackStatus currentStatus];
        completion(report, nil);
      });
    });
}

- (void)applyModsWithProgress:(void (^)(float progress, NSString *status))progressBlock
                   completion:(void (^)(BOOL success, NSString *_Nullable summary,
                                        NSArray<NSString *> *_Nullable warnings,
                                        NSError *_Nullable error))callerCompletion {
    dispatch_block_t endBackground = SKBeginBackgroundWork(@"Apply mods");
    void (^completionBlock)(BOOL, NSString *, NSArray<NSString *> *, NSError *) =
        ^(BOOL success, NSString *summary, NSArray<NSString *> *warnings, NSError *error) {
          endBackground();
          if (success) [self recordSync];
          callerCompletion(success, summary, warnings, error);
        };
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      const char *homeEnv = getenv("SKAPSULE_HOME");
      if (!homeEnv) {
          dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err =
                [NSError errorWithDomain:@"SKModManagerDomain"
                                    code:1
                                userInfo:@{NSLocalizedDescriptionKey: @"SKapsule home directory is not set."}];
            completionBlock(NO, nil, nil, err);
          });
          return;
      }

      NSString *home = [NSString stringWithUTF8String:homeEnv];
      NSString *skPath = [home stringByAppendingPathComponent:@"sk"];
      NSString *rsrcDir = [skPath stringByAppendingPathComponent:@"rsrc"];
      NSFileManager *fm = [NSFileManager defaultManager];

      if (![fm fileExistsAtPath:rsrcDir]) {
          dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err =
                [NSError errorWithDomain:@"SKModManagerDomain"
                                    code:4
                                userInfo:@{
                                    NSLocalizedDescriptionKey:
                                        @"Game is not installed yet. Launch the game first to install game files."
                                }];
            completionBlock(NO, nil, nil, err);
          });
          return;
      }

      NSString *modsPath = [home stringByAppendingPathComponent:@"sk/mods"];
      NSSet<NSString *> *protectedFiles = SKModFilteredFiles();
      // The enabled mods, in the saved order when the player chose one, else most files first (SKModOrder): a later
      // mod wins a shared file, so a small targeted mod beats a broad one.
      NSError *stateError = nil;
      NSArray<NSString *> *applyOrder = [SKModsStore
          enabledNamesInApplyOrderForDirectory:modsPath
                                  filesChanged:^NSInteger(NSString *name) {
                                    return SKModFilesChanged([modsPath stringByAppendingPathComponent:name], protectedFiles);
                                  }
                                         error:&stateError];
      if (!applyOrder) {
          dispatch_async(dispatch_get_main_queue(), ^{
            completionBlock(NO, nil, nil,
                            [NSError errorWithDomain:@"SKModManagerDomain"
                                                code:12
                                            userInfo:@{NSLocalizedDescriptionKey: stateError.localizedDescription ?: @"The mods settings file is damaged."}]);
          });
          return;
      }
      NSMutableArray *zipsOrModpacks = [applyOrder mutableCopy];

      if (zipsOrModpacks.count == 0) {
          dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err = [NSError
                errorWithDomain:@"SKModManagerDomain"
                           code:5
                       userInfo:@{NSLocalizedDescriptionKey: @"No mods are turned on. Add or switch on a mod first."}];
            completionBlock(NO, nil, nil, err);
          });
          return;
      }

      NSLog(@"[SKModManager] Mod order: %@", [zipsOrModpacks componentsJoinedByString:@", "]);

      NSString *codeDir = [skPath stringByAppendingPathComponent:@"code"];
      NSString *classChangesDir = [codeDir stringByAppendingPathComponent:@"class-changes"];
      NSString *localeChangesDir = [codeDir stringByAppendingPathComponent:@"locale-changes"];
      NSString *tempPack = [modsPath stringByAppendingPathComponent:@".temp_pack"];

      // Stops the apply, leaving the previous code jars as they are.
      void (^fail)(NSString *) = ^(NSString *message) {
        [fm removeItemAtPath:classChangesDir error:nil];
        [fm removeItemAtPath:localeChangesDir error:nil];
        [fm removeItemAtPath:tempPack error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
          completionBlock(NO, nil, nil,
                          [NSError errorWithDomain:@"SKModManagerDomain"
                                              code:9
                                          userInfo:@{NSLocalizedDescriptionKey: message}]);
        });
      };

      dispatch_async(dispatch_get_main_queue(), ^{ progressBlock(0.0f, @"Restoring original code jars…"); });
      NSString *restoreError = SKRestorePristineCodeJars(skPath);
      if (restoreError) {
          dispatch_async(dispatch_get_main_queue(),
                         ^{ completionBlock(NO, nil, nil, SKRestoreFailure(restoreError)); });
          return;
      }

      SKPurgeResourceDir(rsrcDir, skPath);

      NSArray *rsrcFiles = [fm contentsOfDirectoryAtPath:rsrcDir error:nil];
      NSMutableArray *jarFiles = [NSMutableArray array];
      for (NSString *file in rsrcFiles) {
          if ([file hasSuffix:@".jar"]) {
              [jarFiles addObject:file];
          }
      }

      NSInteger totalJars = jarFiles.count;
      NSInteger jarsUnpacked = 0;
      for (NSInteger i = 0; i < totalJars; i++) {
          NSString *file = jarFiles[i];
          dispatch_async(dispatch_get_main_queue(), ^{
            float prog = (float)i / totalJars;
            NSString *msg =
                [NSString stringWithFormat:@"Extracting resource [%ld/%ld]: %@", (long)(i + 1), (long)totalJars, file];
            progressBlock(prog, msg);
          });

          NSString *jarPath = [rsrcDir stringByAppendingPathComponent:file];
          if (![SKZipUtils extractZipFile:jarPath toDirectory:rsrcDir checkProtected:NO protectedFiles:nil]) {
              fail([NSString stringWithFormat:@"Couldn't unpack %@. Check free space, then try again.", file]);
              return;
          }
          jarsUnpacked++;
      }
      [fm removeItemAtPath:[skPath stringByAppendingPathComponent:SKRsrcRebuildingMarker] error:nil];

      [fm removeItemAtPath:classChangesDir error:nil];
      [fm createDirectoryAtPath:classChangesDir withIntermediateDirectories:YES attributes:nil error:nil];

      NSString *getdownPath = [skPath stringByAppendingPathComponent:@"getdown.txt"];
      NSString *gameVersion = nil;
      if ([fm fileExistsAtPath:getdownPath]) {
          NSString *gdContent = [NSString stringWithContentsOfFile:getdownPath encoding:NSUTF8StringEncoding error:nil];
          NSArray *lines = [gdContent componentsSeparatedByString:@"\n"];
          for (NSString *line in lines) {
              if ([line hasPrefix:@"version = "]) {
                  gameVersion = [[line substringFromIndex:@"version = ".length]
                      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                  break;
              }
          }
      }

      NSInteger resourceMods = 0;
      NSInteger classMods = 0;
      NSInteger modpacks = 0;
      NSInteger skipped = 0;
      NSMutableArray *warnings = [NSMutableArray array];
      BOOL hasClassMods = NO;

      NSMutableDictionary<NSString *, NSMutableDictionary *> *globalLocaleChanges = [NSMutableDictionary dictionary];

      for (NSInteger i = 0; i < zipsOrModpacks.count; i++) {
          NSString *modFile = zipsOrModpacks[i];
          NSString *modPath = [modsPath stringByAppendingPathComponent:modFile];

          dispatch_async(dispatch_get_main_queue(), ^{
            float prog = (float)(i) / zipsOrModpacks.count;
            NSString *msg =
                [NSString stringWithFormat:@"[%ld/%ld]: %@", (long)(i + 1), (long)zipsOrModpacks.count, modFile];
            progressBlock(prog, msg);
          });

          BOOL isModpack = [SKModsStore isModpack:modFile];
          NSInteger skippedBefore = skipped;

          NSString *modName, *modType, *pxVersion;
          NSDictionary *localeChanges;
          SKParseModMeta([SKZipUtils readModMetadataFromZip:modPath], modFile, &modName, &modType, &pxVersion,
                         &localeChanges);

          BOOL isClassMod = (modType && [modType caseInsensitiveCompare:@"class"] == NSOrderedSame);

          if (isModpack) {
              [fm removeItemAtPath:tempPack error:nil];
              [fm createDirectoryAtPath:tempPack withIntermediateDirectories:YES attributes:nil error:nil];

              if (![SKZipUtils extractZipFile:modPath toDirectory:tempPack checkProtected:NO protectedFiles:nil]) {
                  skipped++;
                  [warnings addObject:[NSString stringWithFormat:@"Modpack '%@' could not be read - SKIPPED", modName]];
                  [fm removeItemAtPath:tempPack error:nil];
                  continue;
              }

              NSArray *innerFiles = [fm contentsOfDirectoryAtPath:tempPack error:nil];
              NSInteger innerApplied = 0;
              for (NSString *innerFile in innerFiles) {
                  if ([innerFile hasSuffix:@".zip"]) {
                      NSString *innerPath = [tempPack stringByAppendingPathComponent:innerFile];

                      NSString *innerName, *innerType, *innerPx;
                      NSDictionary *innerLocale;
                      SKParseModMeta([SKZipUtils readModMetadataFromZip:innerPath], innerFile, &innerName, &innerType,
                                     &innerPx, &innerLocale);

                      BOOL innerIsClass = (innerType && [innerType caseInsensitiveCompare:@"class"] == NSOrderedSame);
                      BOOL innerOK = YES;
                      if (innerIsClass) {
                          if (!innerPx || !gameVersion ||
                              [innerPx caseInsensitiveCompare:gameVersion] == NSOrderedSame) {
                              innerOK = [SKZipUtils extractZipFile:innerPath
                                                       toDirectory:classChangesDir
                                                    checkProtected:YES
                                                    protectedFiles:protectedFiles];
                              if (innerOK) {
                                  classMods++;
                                  hasClassMods = YES;
                                  innerApplied++;
                              }
                          } else {
                              skipped++;
                              [warnings addObject:[NSString stringWithFormat:@"Class mod '%@' requires game version %@ "
                                                                             @"but current is %@ - SKIPPED",
                                                                             innerName, innerPx, gameVersion]];
                          }
                      } else {
                          innerOK = [SKZipUtils extractZipFile:innerPath
                                                   toDirectory:rsrcDir
                                                checkProtected:YES
                                                protectedFiles:protectedFiles];
                          if (innerOK) {
                              resourceMods++;
                              innerApplied++;
                          }
                      }
                      if (!innerOK) {
                          skipped++;
                          [warnings
                              addObject:[NSString stringWithFormat:@"'%@' could not be fully applied", innerName]];
                      }

                      // A mod that did not apply would leave strings for things the game does not have.
                      if (innerOK) SKMergeLocale(globalLocaleChanges, innerLocale);
                  }
              }
              if (innerApplied > 0) modpacks++;
              [fm removeItemAtPath:tempPack error:nil];
          } else if (isClassMod) {
              if (!pxVersion || !gameVersion || [pxVersion caseInsensitiveCompare:gameVersion] == NSOrderedSame) {
                  if ([SKZipUtils extractZipFile:modPath
                                     toDirectory:classChangesDir
                                  checkProtected:YES
                                  protectedFiles:protectedFiles]) {
                      classMods++;
                      hasClassMods = YES;
                  } else {
                      skipped++;
                      [warnings addObject:[NSString stringWithFormat:@"'%@' could not be fully applied", modName]];
                  }
              } else {
                  skipped++;
                  [warnings
                      addObject:[NSString stringWithFormat:
                                              @"Class mod '%@' requires game version %@ but current is %@ - SKIPPED",
                                              modName, pxVersion, gameVersion]];
              }
          } else if ([SKZipUtils extractZipFile:modPath
                                    toDirectory:rsrcDir
                                 checkProtected:YES
                                 protectedFiles:protectedFiles]) {
              resourceMods++;
          } else {
              skipped++;
              [warnings addObject:[NSString stringWithFormat:@"'%@' could not be fully applied", modName]];
          }

          if (isModpack || skipped == skippedBefore) SKMergeLocale(globalLocaleChanges, localeChanges);
      }

      if (hasClassMods) {
          dispatch_async(dispatch_get_main_queue(),
                         ^{ progressBlock(0.95f, @"Merging class changes into config.jar…"); });
          NSString *configJar = [codeDir stringByAppendingPathComponent:@"config.jar"];
          if ([fm fileExistsAtPath:configJar]) {
              NSString *configNewJar = [codeDir stringByAppendingPathComponent:@"config-new.jar"];
              NSString *configOldJar = [codeDir stringByAppendingPathComponent:@"config-old.jar"];

              if (![SKZipUtils extractJarWithoutOverwrite:configJar toDirectory:classChangesDir] ||
                  ![SKZipUtils createZipFileFromDirectory:classChangesDir toZipPath:configNewJar]) {
                  [fm removeItemAtPath:configNewJar error:nil];
                  fail(@"Couldn't build the modded config.jar. Check free space, then try again.");
                  return;
              }
              if (!SKReplaceFile(fm, configJar, configNewJar, configOldJar)) {
                  [fm removeItemAtPath:configNewJar error:nil];
                  fail(@"Couldn't replace config.jar.");
                  return;
              }
          }
      }
      [fm removeItemAtPath:classChangesDir error:nil];

      if (globalLocaleChanges.count > 0) {
          dispatch_async(dispatch_get_main_queue(), ^{ progressBlock(0.98f, @"Applying locale changes…"); });
          NSString *projectxConfig = [codeDir stringByAppendingPathComponent:@"projectx-config.jar"];
          if ([fm fileExistsAtPath:projectxConfig]) {
              [fm removeItemAtPath:localeChangesDir error:nil];
              [fm createDirectoryAtPath:localeChangesDir withIntermediateDirectories:YES attributes:nil error:nil];

              BOOL localeOK = [SKZipUtils extractZipFile:projectxConfig
                                             toDirectory:localeChangesDir
                                          checkProtected:NO
                                          protectedFiles:nil];

              for (NSString *bundlePath in globalLocaleChanges) {
                  if (!localeOK) break;
                  // Bundle names come from mod.json and must stay inside the extracted i18n folder.
                  NSString *propsPath =
                      [bundlePath hasPrefix:@"/"] || [bundlePath containsString:@"\\"]
                          ? nil
                          : [SKZipUtils safeDestinationForEntry:[@"rsrc/i18n/" stringByAppendingString:bundlePath]
                                                    inDirectory:localeChangesDir];
                  if (!propsPath) {
                      NSLog(@"[SKModManager] Ignoring locale bundle with an unsafe path: %@", bundlePath);
                      continue;
                  }
                  BOOL propsIsDir = NO;
                  if ([fm fileExistsAtPath:propsPath isDirectory:&propsIsDir] && !propsIsDir) {
                      // Java reads .properties as ISO-8859-1; a file with accents is not valid UTF-8, and treating it
                      // as empty would overwrite every vanilla string in the bundle.
                      NSStringEncoding propsEncoding = NSUTF8StringEncoding;
                      NSString *propsContent = [NSString stringWithContentsOfFile:propsPath
                                                                         encoding:propsEncoding
                                                                            error:nil];
                      if (!propsContent) {
                          propsEncoding = NSISOLatin1StringEncoding;
                          propsContent = [NSString stringWithContentsOfFile:propsPath encoding:propsEncoding error:nil];
                      }
                      if (!propsContent) {
                          NSLog(@"[SKModManager] Leaving unreadable locale bundle alone: %@", bundlePath);
                          continue;
                      }
                      NSMutableDictionary *properties = [NSMutableDictionary dictionary];
                      NSArray *lines = [propsContent componentsSeparatedByString:@"\n"];
                      for (NSString *line in lines) {
                          NSString *trimmed =
                              [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                          if ([trimmed hasPrefix:@"#"] || [trimmed hasPrefix:@"!"] || trimmed.length == 0) continue;
                          NSRange range = [trimmed rangeOfString:@"="];
                          if (range.location != NSNotFound) {
                              NSString *key = [[trimmed substringToIndex:range.location]
                                  stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                              NSString *val = [[trimmed substringFromIndex:range.location + 1]
                                  stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                              properties[key] = val;
                          }
                      }

                      NSDictionary *overrides = globalLocaleChanges[bundlePath];
                      for (NSString *key in overrides) {
                          properties[key] = overrides[key];
                      }

                      NSMutableString *newContent = [NSMutableString string];
                      for (NSString *key in properties) {
                          [newContent appendFormat:@"%@=%@\n", key, properties[key]];
                      }
                      if (![newContent writeToFile:propsPath atomically:YES encoding:propsEncoding error:nil]) {
                          localeOK = NO;
                      }
                  }
              }

              NSString *newJar = [codeDir stringByAppendingPathComponent:@"projectx-config-new.jar"];
              NSString *oldJar = [codeDir stringByAppendingPathComponent:@"projectx-config-old.jar"];
              if (!localeOK || ![SKZipUtils createZipFileFromDirectory:localeChangesDir toZipPath:newJar]) {
                  [fm removeItemAtPath:newJar error:nil];
                  fail(@"Couldn't build the modded projectx-config.jar. Check free space, then try again.");
                  return;
              }
              if (!SKReplaceFile(fm, projectxConfig, newJar, oldJar)) {
                  [fm removeItemAtPath:newJar error:nil];
                  fail(@"Couldn't replace projectx-config.jar.");
                  return;
              }
          }
          [fm removeItemAtPath:localeChangesDir error:nil];
      }

      [fm removeItemAtPath:[rsrcDir stringByAppendingPathComponent:@"mod.json"] error:nil];
      [fm removeItemAtPath:[rsrcDir stringByAppendingPathComponent:@"mod.png"] error:nil];

      dispatch_async(dispatch_get_main_queue(), ^{
        NSString *msg = [NSString
            stringWithFormat:@"Applied: %ld mods (%ld resource, %ld class, %ld modpacks).\nUnpacked %ld resources.",
                             (long)(resourceMods + classMods + modpacks), (long)resourceMods, (long)classMods,
                             (long)modpacks, (long)jarsUnpacked];
        completionBlock(YES, msg, warnings, nil);
      });
    });
}

- (void)removeModsWithProgress:(void (^)(float progress, NSString *status))progressBlock
                    completion:(void (^)(BOOL success, NSString *_Nullable summary,
                                         NSError *_Nullable error))callerCompletion {
    dispatch_block_t endBackground = SKBeginBackgroundWork(@"Remove mods");
    void (^completionBlock)(BOOL, NSString *, NSError *) = ^(BOOL success, NSString *summary, NSError *error) {
      endBackground();
      if (success) [self recordSync];
      callerCompletion(success, summary, error);
    };
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
      const char *homeEnv = getenv("SKAPSULE_HOME");
      if (!homeEnv) {
          dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err =
                [NSError errorWithDomain:@"SKModManagerDomain"
                                    code:1
                                userInfo:@{NSLocalizedDescriptionKey: @"SKapsule home directory is not set."}];
            completionBlock(NO, nil, err);
          });
          return;
      }

      NSString *home = [NSString stringWithUTF8String:homeEnv];
      NSString *skPath = [home stringByAppendingPathComponent:@"sk"];
      NSString *rsrcDir = [skPath stringByAppendingPathComponent:@"rsrc"];
      NSFileManager *fm = [NSFileManager defaultManager];

      if (![fm fileExistsAtPath:rsrcDir]) {
          dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err = [NSError errorWithDomain:@"SKModManagerDomain"
                                               code:6
                                           userInfo:@{NSLocalizedDescriptionKey: @"Game is not installed yet."}];
            completionBlock(NO, nil, err);
          });
          return;
      }

      // Class and locale mods live in the code jars, not rsrc/.
      dispatch_async(dispatch_get_main_queue(), ^{ progressBlock(0.0f, @"Restoring original code jars…"); });
      NSString *restoreError = SKRestorePristineCodeJars(skPath);
      if (restoreError) {
          dispatch_async(dispatch_get_main_queue(), ^{ completionBlock(NO, nil, SKRestoreFailure(restoreError)); });
          return;
      }

      SKPurgeResourceDir(rsrcDir, skPath);

      NSArray *rsrcFiles = [fm contentsOfDirectoryAtPath:rsrcDir error:nil];
      NSMutableArray *jarFiles = [NSMutableArray array];
      for (NSString *file in rsrcFiles) {
          if ([file hasSuffix:@".jar"]) {
              [jarFiles addObject:file];
          }
      }

      NSInteger totalJars = jarFiles.count;
      NSInteger jarsUnpacked = 0;
      for (NSInteger i = 0; i < totalJars; i++) {
          NSString *file = jarFiles[i];
          dispatch_async(dispatch_get_main_queue(), ^{
            float prog = (float)i / totalJars;
            NSString *msg =
                [NSString stringWithFormat:@"Extracting resource [%ld/%ld]: %@", (long)(i + 1), (long)totalJars, file];
            progressBlock(prog, msg);
          });

          NSString *jarPath = [rsrcDir stringByAppendingPathComponent:file];
          if (![SKZipUtils extractZipFile:jarPath toDirectory:rsrcDir checkProtected:NO protectedFiles:nil]) {
              dispatch_async(dispatch_get_main_queue(), ^{
                completionBlock(NO, nil,
                                [NSError errorWithDomain:@"SKModManagerDomain"
                                                    code:9
                                                userInfo:@{
                                                    NSLocalizedDescriptionKey: [NSString
                                                        stringWithFormat:@"Couldn't unpack %@. Check free space, "
                                                                         @"then try again.",
                                                                         file]
                                                }]);
              });
              return;
          }
          jarsUnpacked++;
      }
      [fm removeItemAtPath:[skPath stringByAppendingPathComponent:SKRsrcRebuildingMarker] error:nil];

      dispatch_async(dispatch_get_main_queue(), ^{
        NSString *msg =
            [NSString stringWithFormat:@"Mods removed successfully!\nUnpacked %ld resources.", (long)jarsUnpacked];
        completionBlock(YES, msg, nil);
      });
    });
}

@end
