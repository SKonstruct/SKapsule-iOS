// Host-side tests of the game preferences prepared before each start. Built and run by `make test`.
#import <stdio.h>
#import "SKGamePrefs.h"

static int failures = 0;
#define CHECK(cond, msg)                                   \
    do {                                                   \
        if (!(cond)) {                                     \
            printf("FAIL: %s (line %d)\n", msg, __LINE__); \
            failures++;                                    \
        }                                                  \
    } while (0)

static NSString *entry(NSString *key, NSString *value) {
    return [NSString stringWithFormat:@"  <entry key=\"%@\" value=\"%@\"/>\n", key, value];
}
static NSString *prefs(NSString *entries) {
    return [NSString stringWithFormat:@"<map MAP_XML_VERSION=\"1.0\">\n%@</map>\n", entries];
}
static BOOL has(NSString *text, NSString *key, NSString *value) {
    return [text componentsSeparatedByString:[NSString stringWithFormat:@"key=\"%@\"", key]].count == 2 &&
           [text containsString:entry(key, value)];
}

int main(void) {
    @autoreleasepool {
        NSString *volume = entry(@"music_volume", @"0.5"), *target = entry(@"auto_target", @"true"),
                 *noCull = entry(@"cull_transients_prod", @"false");
        NSString * (^graphics)(NSString *, NSString *, NSString *) =
            ^(NSString *compat, NSString *effects, NSString *quality) {
              return prefs([@[
                  target, noCull, entry(@"compatibility_mode", compat), entry(@"render_effects", effects),
                  entry(@"render_quality", quality)
              ] componentsJoinedByString:@""]);
            };
        NSString *old = graphics(@"true", @"false", @"LOW"), *set = graphics(@"false", @"true", @"LOW");
        BOOL (^isSet)(NSString *) = ^BOOL(NSString *text) {
          return has(text, @"compatibility_mode", @"false") && has(text, @"render_effects", @"true") &&
                 has(text, @"render_quality", @"LOW");
        };
        CHECK([SKGamePrefsMigrated(old, YES) isEqualToString:set], "the graphics are set, nothing else changes");
        CHECK([SKGamePrefsMigrated(old, NO) isEqualToString:old], "and are left alone afterwards");
        CHECK([SKGamePrefsMigrated(graphics(@"true", @"false", @"HIGH"), YES)
                  isEqualToString:graphics(@"false", @"true", @"HIGH")],
              "the quality a player chose stays");
        NSString *added = SKGamePrefsMigrated(prefs(volume), YES);
        CHECK(isSet(added) && has(added, @"auto_target", @"false") &&
                  has(added, @"cull_transients_prod", @"true") && [added containsString:volume],
              "missing keys are added");
        CHECK([SKGamePrefsMigrated(prefs(target), NO)
                  isEqualToString:prefs([target stringByAppendingString:entry(@"cull_transients_prod", @"true")])],
              "cull transients is added after the graphics were set too");
        CHECK([SKGamePrefsMigrated(@"<map", YES) isEqualToString:@"<map"], "a damaged file stays as it is");

        NSFileManager *files = NSFileManager.defaultManager;
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *file = [root stringByAppendingPathComponent:@"projectx/prefs.xml"];
        NSString * (^stored)(void) =
            ^{ return [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil]; };
        CHECK(SKGamePrefsPrepare(root, nil) && isSet(stored()), "a fresh install starts with them");
        [old writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        CHECK(SKGamePrefsPrepare(root, nil) && [stored() isEqualToString:old],
              "a player's own choice after that is kept");
        [files removeItemAtPath:[root stringByAppendingPathComponent:SKGraphicsMarker] error:nil];
        CHECK(SKGamePrefsPrepare(root, nil) && [stored() isEqualToString:set],
              "the first start after the update sets them");
        [files removeItemAtPath:[root stringByAppendingPathComponent:SKGraphicsMarker] error:nil];
        [@"<map" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        CHECK(!SKGamePrefsPrepare(root, nil) && [stored() isEqualToString:@"<map"], "a damaged file is not replaced");
        CHECK(![files fileExistsAtPath:[root stringByAppendingPathComponent:SKGraphicsMarker]], "and is tried again");
        [files removeItemAtPath:root error:nil];
    }
    if (!failures) printf("game preference tests passed\n");
    return failures ? 1 : 0;
}
