// Host-side tests of the editors manifest. Built and run by `make test`. The same cases run on Android (EditorsPackTest.kt).
#import <stdio.h>
#import "SKEditorsPack.h"

static int failures = 0;
#define CHECK(cond, msg)                                   \
    do {                                                   \
        if (!(cond)) {                                     \
            printf("FAIL: %s (line %d)\n", msg, __LINE__); \
            failures++;                                    \
        }                                                  \
  } while (0)

static NSData *Json(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }

int main(void) {
    @autoreleasepool {
        NSString *sha = [@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
        NSString *good = [NSString stringWithFormat:@"{\"jar\":{\"name\":\"skradle-editors.jar\",\"sha256\":\"%@\",\"size\":10},"
                                                    @"\"mobile_jar\":{\"name\":\"skradle-editors-mobile.jar\",\"sha256\":\"%@\",\"size\":5},"
                                                    @"\"game\":{\"code_sha256\":\"%@\"}}",
                                                    sha, [sha uppercaseString], [sha uppercaseString]];
        SKEditorsManifest *m = [SKEditorsPack parseManifest:Json(good)];
        CHECK(m != nil, "manifest with mobile_jar parses");
        CHECK([m.jarName isEqualToString:@"skradle-editors-mobile.jar"], "mobile jar name");
        CHECK([m.jarSha256 isEqualToString:sha], "sha lowercased");
        CHECK(m.jarSize == 5, "mobile jar size");
        CHECK([m.gameCodeSha256 isEqualToString:sha], "game sha lowercased");

        NSString *old = [NSString stringWithFormat:@"{\"jar\":{\"name\":\"skradle-editors.jar\",\"sha256\":\"%@\",\"size\":10},"
                                                   @"\"game\":{\"code_sha256\":\"%@\"}}", sha, sha];
        CHECK([SKEditorsPack parseManifest:Json(old)] == nil, "a manifest without mobile_jar is refused");
        CHECK([SKEditorsPack parseManifest:Json(@"not json")] == nil, "garbage refused");
        NSString *shortSha = [good stringByReplacingOccurrencesOfString:[sha uppercaseString] withString:@"abc"];
        CHECK([SKEditorsPack parseManifest:Json(shortSha)] == nil, "short checksum refused");
        NSString *path = [good stringByReplacingOccurrencesOfString:@"skradle-editors-mobile.jar" withString:@"../x.jar"];
        CHECK([SKEditorsPack parseManifest:Json(path)] == nil, "path in the jar name refused");
    }
    if (failures) printf("%d failure(s)\n", failures);
    else printf("SKEditorsPackTests OK\n");
    return failures ? 1 : 0;
}
