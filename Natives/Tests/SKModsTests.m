// Host-side tests of the Mods page's logic: state file, presets, scan, import, filters. Built and run by `make test`.
// The same cases run on Android (ModsStateTest, ModsScanTest, ModsImportTest, ModsListTest); the fixtures are shared.
#import <stdio.h>
#import "SKModsImport.h"
#import "SKModsList.h"
#import "SKModsScan.h"
#import "SKModsState.h"
#import <zlib.h>
#import "SKZipUtils.h"

static int failures = 0;
#define CHECK(cond, msg)                                   \
    do {                                                   \
        if (!(cond)) {                                     \
            printf("FAIL: %s (line %d)\n", msg, __LINE__); \
            failures++;                                    \
        }                                                  \
    } while (0)

static NSSet *Set(NSArray *a) { return [NSSet setWithArray:a]; }
static SKModsState *Empty(void) { return [[SKModsState alloc] init]; }

static NSString *MakeDir(void) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}

static void Le(NSMutableData *d, uint32_t v, int bytes) {
    for (int i = 0; i < bytes; i++) { uint8_t b = (v >> (8 * i)) & 255; [d appendBytes:&b length:1]; }
}

/// A zip with the given entries (path -> bytes), stored uncompressed, written here because SKZipUtils leaves mod.json out.
static NSData *ZipData(NSDictionary<NSString *, NSData *> *files) {
    NSMutableData *out = [NSMutableData data], *central = [NSMutableData data];
    for (NSString *path in [files.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSData *name = [path dataUsingEncoding:NSUTF8StringEncoding], *body = files[path];
        uint32_t crc = (uint32_t)crc32(0L, body.bytes, (uInt)body.length), offset = (uint32_t)out.length;
        Le(out, 0x04034b50, 4); Le(out, 20, 2); Le(out, 0, 2); Le(out, 0, 2); Le(out, 0, 2); Le(out, 0x21, 2);
        Le(out, crc, 4); Le(out, (uint32_t)body.length, 4); Le(out, (uint32_t)body.length, 4); Le(out, (uint32_t)name.length, 2); Le(out, 0, 2);
        [out appendData:name]; [out appendData:body];
        Le(central, 0x02014b50, 4); Le(central, 20, 2); Le(central, 20, 2); Le(central, 0, 2); Le(central, 0, 2); Le(central, 0, 2); Le(central, 0x21, 2);
        Le(central, crc, 4); Le(central, (uint32_t)body.length, 4); Le(central, (uint32_t)body.length, 4); Le(central, (uint32_t)name.length, 2);
        Le(central, 0, 2); Le(central, 0, 2); Le(central, 0, 2); Le(central, 0, 2); Le(central, 0, 4); Le(central, offset, 4);
        [central appendData:name];
    }
    uint32_t start = (uint32_t)out.length;
    [out appendData:central];
    Le(out, 0x06054b50, 4); Le(out, 0, 2); Le(out, 0, 2); Le(out, (uint32_t)files.count, 2); Le(out, (uint32_t)files.count, 2);
    Le(out, (uint32_t)central.length, 4); Le(out, start, 4); Le(out, 0, 2);
    return out;
}

static NSString *MakeZip(NSString *dir, NSString *name, NSDictionary<NSString *, id> *files) {
    NSMutableDictionary *data = [NSMutableDictionary dictionary];
    for (NSString *p in files) data[p] = [files[p] isKindOfClass:NSData.class] ? files[p] : [files[p] dataUsingEncoding:NSUTF8StringEncoding];
    NSString *out = [dir stringByAppendingPathComponent:name];
    [ZipData(data) writeToFile:out atomically:NO];
    return out;
}

static NSSet *Prot(void) { return Set(@[ @"config/item.dat" ]); }

int main(void) {
    @autoreleasepool {
        NSString *fixtures = [[@__FILE__ stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"fixtures"];

        // --- state file ---
        NSError *err = nil;
        SKModsState *full = [SKModsStore parseData:[NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"mods-state-full.json"]] error:&err];
        CHECK(full != nil, "the shared fixture reads");
        CHECK([full.disabled isEqualToSet:Set(@[ @"Old Look.zip" ])], "fixture: disabled");
        CHECK([full.order isEqualToArray:(@[ @"Sounds.jar", @"Pack.modpack", @"Old Look.zip" ])], "fixture: order");
        CHECK(full.autoSort && !full.autoSort.boolValue && !full.isAuto, "fixture: manual order");
        CHECK(full.presets.count == 2, "fixture: presets");
        SKModsState *again = [SKModsStore parseData:[SKModsStore serialize:full] error:nil];
        CHECK([again isEqual:full], "write then read gives the same state");
        SKModsState *legacy = [SKModsStore parseData:[NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"mods-state-legacy.json"]] error:nil];
        CHECK(legacy && [legacy.disabled containsObject:@"A.zip"] && legacy.presets.count == 0 && legacy.isAuto, "an old file without presets loads");
        CHECK([SKModsStore parseData:[@"{\"disabled\":[1]}" dataUsingEncoding:NSUTF8StringEncoding] error:&err] == nil &&
                  err.code == SKModsErrorDamaged,
              "a wrong type is damaged, not defaults");
        CHECK([SKModsStore parseData:[@"nope" dataUsingEncoding:NSUTF8StringEncoding] error:nil] == nil, "garbage is damaged");
        CHECK([SKModsStore parseData:[@"{\"auto_sort\":\"yes\"}" dataUsingEncoding:NSUTF8StringEncoding] error:nil] == nil, "auto_sort must be a bool");

        NSString *dir = MakeDir();
        CHECK([SKModsStore readFromDirectory:dir error:nil].disabled.count == 0, "a missing file is defaults");
        [@"{broken" writeToFile:[dir stringByAppendingPathComponent:SKModsStateFile] atomically:NO encoding:NSUTF8StringEncoding error:nil];
        CHECK([SKModsStore readFromDirectory:dir error:&err] == nil && err.code == SKModsErrorDamaged, "damaged file on disk is an error");
        [NSFileManager.defaultManager removeItemAtPath:[dir stringByAppendingPathComponent:SKModsStateFile] error:nil];
        [SKModsStore updateDirectory:dir change:^SKModsState *(SKModsState *s, NSError **e) { return [s withEnabled:@[ @"x.zip" ] on:NO]; } error:nil];
        CHECK([[SKModsStore readFromDirectory:dir error:nil].disabled containsObject:@"x.zip"], "update writes and reads back");

        // --- names and order ---
        CHECK([SKModsStore isModFileName:@"A.ZIP"] && [SKModsStore isModFileName:@"b.jar"] && [SKModsStore isModFileName:@"c.modpack"], "extensions, any case");
        CHECK(![SKModsStore isModFileName:@".hidden.zip"] && ![SKModsStore isModFileName:@"a/b.zip"] && ![SKModsStore isModFileName:@"a.txt"], "bad names");
        NSArray *chosen = [SKModsStore names:@[ @"a", @"b", @"c" ] inChosenOrder:@[ @"c", @"zz", @"a" ]];
        CHECK([chosen isEqualToArray:(@[ @"c", @"a", @"b" ])], "chosen first, new last");
        SKModsState *moved = [Empty() moved:@[ @"a", @"b", @"c" ] file:@"c" to:0 error:nil];
        CHECK([moved.order isEqualToArray:(@[ @"c", @"a", @"b" ])] && !moved.isAuto, "moving keeps the whole order as the player's");
        SKModsState *off = [Empty() withAutoSort:NO shown:@[ @"b", @"a" ]];
        CHECK([off.order isEqualToArray:(@[ @"b", @"a" ])] && !off.isAuto, "auto off keeps the order in use");
        CHECK([off withAutoSort:YES shown:@[]].isAuto, "auto on works it out again");

        // --- presets ---
        CHECK([SKModsStore cleanPresetName:@"  Quiet  " error:nil] != nil && [[SKModsStore cleanPresetName:@"  Quiet  " error:nil] isEqual:@"Quiet"], "names are trimmed");
        CHECK([SKModsStore cleanPresetName:@"" error:&err] == nil && err.code == SKModsErrorNameInvalid, "empty name");
        CHECK([SKModsStore cleanPresetName:[@"" stringByPaddingToLength:61 withString:@"a" startingAtIndex:0] error:nil] == nil, "61 characters is too long");
        CHECK([SKModsStore cleanPresetName:@"a\tb" error:nil] == nil, "control characters");
        CHECK([SKModsStore cleanPresetName:@"sirdank's MODPACK" error:&err] == nil && err.code == SKModsErrorNameIsPack, "the pack's name is taken");
        NSSet *present = Set(@[ @"a.zip", @"b.zip", @"c.zip" ]);
        NSSet *synced = Set(@[ @"a.zip", @"b.zip", @"gone.zip" ]);
        SKModsState *s = Empty();
        NSArray<SKModsPreset *> *list = [s presetListPresent:present synced:synced];
        CHECK(list.count == 1 && list[0].builtin && [list[0].files isEqualToSet:Set(@[ @"a.zip", @"b.zip" ])], "the pack preset is the synced files still here");
        CHECK([s currentPresetPresent:present synced:synced] == nil, "everything on is Custom here");
        SKModsState *packOn = [s withPreset:SKModsPackPreset present:present synced:synced error:nil];
        CHECK([packOn.disabled isEqualToSet:Set(@[ @"c.zip" ])], "activating turns every other mod off");
        CHECK([[packOn currentPresetPresent:present synced:synced] isEqual:SKModsPackPreset], "and then reads as current");
        CHECK([packOn.presets count] == 0, "the pack preset is never stored");
        NSString *savedName = nil;
        SKModsState *saved = [packOn savedPreset:@" Mine " enabledNow:[packOn enabledNow:present] saved:&savedName error:nil];
        CHECK([savedName isEqual:@"Mine"] && saved.presets[@"Mine"].count == 2, "saving keeps what was on");
        SKModsState *replaced = [saved savedPreset:@"Mine" enabledNow:Set(@[ @"c.zip" ]) saved:nil error:nil];
        CHECK([replaced.presets[@"Mine"] isEqualToArray:@[ @"c.zip" ]], "the same name is replaced");
        CHECK([saved renamedPreset:@"Mine" to:SKModsPackPreset error:&err] == nil, "cannot rename onto the pack's name");
        SKModsState *two = [saved savedPreset:@"Other" enabledNow:Set(@[]) saved:nil error:nil];
        CHECK([two renamedPreset:@"Mine" to:@"Other" error:&err] == nil && err.code == SKModsErrorNameTaken, "rename onto another preset");
        CHECK([[saved renamedPreset:@"Mine" to:@"Better" error:nil].presets objectForKey:@"Better"] != nil, "rename");
        CHECK([saved deletedPreset:SKModsPackPreset error:&err] == nil && err.code == SKModsErrorBuiltin, "the pack preset cannot be deleted");
        CHECK([[saved deletedPreset:@"Mine" error:nil].presets count] == 0, "delete");
        SKModsState *forgot = [[[saved withEnabled:@[ @"a.zip" ] on:NO] withAutoSort:NO shown:@[ @"a.zip", @"b.zip" ]] forget:@"a.zip"];
        CHECK(![forgot.disabled containsObject:@"a.zip"] && ![forgot.order containsObject:@"a.zip"] && ![forgot.presets[@"Mine"] containsObject:@"a.zip"],
              "removing a mod removes it everywhere");

        // --- apply order and fingerprint ---
        NSString *mods = MakeDir();
        MakeZip(mods, @"Big.zip", @{@"a/1.png" : @"x", @"a/2.png" : @"x", @"a/3.png" : @"x"});
        MakeZip(mods, @"Small.zip", @{@"a/1.png" : @"x"});
        MakeZip(mods, @"Off.zip", @{@"a/1.png" : @"x"});
        [SKModsStore updateDirectory:mods change:^SKModsState *(SKModsState *st, NSError **e) { return [st withEnabled:@[ @"Off.zip" ] on:NO]; } error:nil];
        NSArray *auto1 = [SKModsStore enabledNamesInApplyOrderForDirectory:mods filesChanged:^NSInteger(NSString *n) { return [n isEqual:@"Big.zip"] ? 3 : 1; } error:nil];
        CHECK([auto1 isEqualToArray:(@[ @"Big.zip", @"Small.zip" ])], "disabled mods are skipped, broadest first");
        CHECK([[SKModsStore orderStampForDirectory:mods] isEqual:@""], "automatic has no stamp");
        [SKModsStore updateDirectory:mods change:^SKModsState *(SKModsState *st, NSError **e) { return [st moved:@[ @"Big.zip", @"Small.zip" ] file:@"Big.zip" to:1 error:e]; } error:nil];
        NSArray *manual = [SKModsStore enabledNamesInApplyOrderForDirectory:mods filesChanged:^NSInteger(NSString *n) { return 0; } error:nil];
        CHECK([manual isEqualToArray:(@[ @"Small.zip", @"Big.zip" ])], "a saved order is honoured");
        CHECK([[SKModsStore orderStampForDirectory:mods] isEqual:@"Small.zip,Big.zip"], "manual stamp is the order");

        // --- scan ---
        NSString *sd = MakeDir();
        NSString *pic = MakeZip(sd, @"Shiny.zip", @{@"mod.json" : @"{\"name\":\"Shiny Swords\",\"version\":\"1.2\",\"author\":\"Ada\",\"description\":\"d\",}",
                                                   @"rsrc/item/sword.png" : @"x", @"config/item.dat" : @"x", @"sound/a.ogg" : @"x", @"readme.txt" : @"x"});
        SKModsUnusable *bad = nil;
        SKModsScanned *m = [SKModsScan scanFile:pic gameVersion:nil protectedFiles:Prot() problem:&bad];
        CHECK(m != nil, "a zip scans");
        CHECK([m.title isEqual:@"Shiny Swords"] && [m.info.author isEqual:@"Ada"] && [m.info.version isEqual:@"1.2"], "mod.json read, trailing comma tolerated");
        CHECK(m.files == 3, "metadata and protected files do not count");
        CHECK([m.tags containsObject:@"textures"] && [m.tags containsObject:@"audio"] && [m.tags containsObject:@"resources"], "tags from the files");
        BOOL protectedWarned = NO;
        for (SKModsWarning *w in m.warnings) if (w.warningKind == SKModsWarningProtectedLeftOut && w.count == 1) protectedWarned = YES;
        CHECK(protectedWarned, "protected file warning");
        NSString *garbage = [sd stringByAppendingPathComponent:@"junk.zip"];
        [@"not a zip" writeToFile:garbage atomically:NO encoding:NSUTF8StringEncoding error:nil];
        CHECK([SKModsScan scanFile:garbage gameVersion:nil protectedFiles:Prot() problem:&bad] == nil && bad.detail.length > 0, "garbage is unusable");
        NSString *cls = MakeZip(sd, @"Code.zip", @{@"mod.json" : @"{\"type\":\"class\",\"pxVersion\":\"20260101\"}", @"a/B.class" : @"x"});
        SKModsScanned *c = [SKModsScan scanFile:cls gameVersion:@"20250101" protectedFiles:Prot() problem:nil];
        CHECK(c.incompatible && [c.tags containsObject:@"code"], "a class mod for another version is incompatible");
        CHECK(![SKModsScan scanFile:cls gameVersion:@"20260101" protectedFiles:Prot() problem:nil].incompatible, "same version is fine");
        NSString *under = MakeZip(sd, @"Rsrc.zip", @{@"rsrc/a.png" : @"x"});
        BOOL allRsrc = NO;
        for (SKModsWarning *w in [SKModsScan scanFile:under gameVersion:nil protectedFiles:Prot() problem:nil].warnings) if (w.warningKind == SKModsWarningAllUnderRsrc) allRsrc = YES;
        CHECK(allRsrc, "everything under rsrc/ warns");

        // modpack: its mods are the top-level zips; a bad one is skipped with a warning
        NSData *innerZip = ZipData(@{@"a/1.png" : [@"x" dataUsingEncoding:NSUTF8StringEncoding], @"a/2.png" : [@"x" dataUsingEncoding:NSUTF8StringEncoding]});
        NSString *mp = MakeZip(sd, @"Pack.modpack", @{@"inner.zip" : innerZip, @"broken.zip" : @"garbage"});
        SKModsScanned *pk = [SKModsScan scanFile:mp gameVersion:nil protectedFiles:Prot() problem:nil];
        CHECK(pk.modpack && pk.parts.count == 1 && pk.files == 2 && [pk.tags containsObject:@"modpack"], "a modpack's parts are its inner zips");
        BOOL skipped = NO;
        for (SKModsWarning *w in pk.warnings) if (w.warningKind == SKModsWarningPartSkipped && [w.text isEqual:@"broken.zip"]) skipped = YES;
        CHECK(skipped, "an unreadable part is skipped with a warning");

        // picture rules
        NSMutableData *png = [NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" length:16];
        uint8_t dims[8] = {0, 0, 0, 64, 0, 0, 0, 64};
        [png appendBytes:dims length:8];
        CHECK([SKModsScan checkedImage:png] != nil, "a small PNG passes");
        uint8_t big[8] = {0, 0, 0x10, 0, 0, 0, 0, 64};
        NSMutableData *bigPng = [NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" length:16];
        [bigPng appendBytes:big length:8];
        CHECK([SKModsScan checkedImage:bigPng] == nil, "over 1024 wide is refused");
        CHECK([SKModsScan checkedImage:[@"GIF89a......................" dataUsingEncoding:NSUTF8StringEncoding]] == nil, "only PNG and JPEG by header");

        // conflicts: later wins; a class and a resource of the same name do not collide
        SKModsScanned *x = [SKModsScan scanFile:[MakeZip(sd, @"x.zip", @{@"rsrc/s.png" : @"1", @"rsrc/t.png" : @"1"}) copy] gameVersion:nil protectedFiles:Prot() problem:nil];
        SKModsScanned *y = [SKModsScan scanFile:[MakeZip(sd, @"y.zip", @{@"rsrc/s.png" : @"2"}) copy] gameVersion:nil protectedFiles:Prot() problem:nil];
        NSArray *cf = [SKModsScan conflicts:@[ x, y ]];
        CHECK(cf.count == 1 && [[cf[0] loser] isEqual:@"x.zip"] && [[cf[0] winner] isEqual:@"y.zip"] && [cf[0] count] == 1, "the later mod wins a shared file");
        NSDictionary *cw = [SKModsScan conflictWarningsForMods:@[ x, y ] conflicts:cf];
        CHECK([cw[@"x.zip"][0] warningKind] == SKModsWarningOverriddenBy && [cw[@"y.zip"][0] warningKind] == SKModsWarningOverrides, "conflict warnings on both rows");

        // --- import ---
        NSString *imp = MakeDir();
        NSString *good = MakeZip(MakeDir(), @"Good.zip", @{@"rsrc/a.png" : @"x"});
        NSData *goodData = [NSData dataWithContentsOfFile:good];
        SKModsImportResult * (^add)(NSString *, NSData *) = ^SKModsImportResult *(NSString *name, NSData *d) {
          return [SKModsImport addToDirectory:imp name:name size:d.length gameVersion:nil protectedFiles:Prot() open:^NSInputStream * { return [NSInputStream inputStreamWithData:d]; }];
        };
        SKModsImportResult *r1 = add(@"Good.zip", goodData);
        CHECK(!r1.refused && [r1.addedAs isEqual:@"Good.zip"] && !r1.renamed, "a good mod is added");
        SKModsImportResult *r2 = add(@"Good.zip", goodData);
        CHECK(!r2.refused && [r2.addedAs isEqual:@"Good (2).zip"] && r2.renamed, "a taken name gets a number");
        CHECK([add(@"notes.txt", goodData) why] == SKModsWhyNotAModFile, "wrong extension");
        CHECK([add(@".secret.zip", goodData) why] == SKModsWhyHiddenName, "hidden name");
        CHECK([add(@"Junk.zip", [@"nope" dataUsingEncoding:NSUTF8StringEncoding]) why] == SKModsWhyNotUsable, "not an archive");
        NSData *empty = [NSData dataWithContentsOfFile:MakeZip(MakeDir(), @"E.zip", @{@"mod.json" : @"{}"})];
        CHECK([add(@"Empty.zip", empty) why] == SKModsWhyNoFiles, "nothing a mod could change");
        SKModsWhy why;
        CHECK([SKModsImport refusesName:@"Huge.zip" size:(long long)SKModsMaxFileBytes + 1 why:&why] && why == SKModsWhyTooLarge, "over the size cap");
        NSMutableArray *left = [NSMutableArray array];
        for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:imp error:nil]) if ([n hasPrefix:@".adding-"]) [left addObject:n];
        CHECK(left.count == 0, "no temporary files are left behind");
        CHECK([[SKModsImport numbered:@"A.zip" n:3] isEqual:@"A (3).zip"] && [[SKModsImport numbered:@"A.zip" n:1] isEqual:@"A.zip"], "numbered names");

        // --- filters ---
        NSArray *items = @[
            [SKModsItem itemWithFile:@"a.zip" enabled:YES warning:NO tags:Set(@[ @"textures" ]) search:[SKModsList searchTextWithTitle:@"Alpha" file:@"a.zip" author:@"Ada" description:@"blue" tags:@[ @"textures" ]]],
            [SKModsItem itemWithFile:@"b.zip" enabled:NO warning:YES tags:Set(@[ @"audio" ]) search:[SKModsList searchTextWithTitle:@"Beta" file:@"b.zip" author:@"" description:@"" tags:@[ @"audio" ]]],
            [SKModsItem itemWithFile:@"c.zip" enabled:YES warning:YES tags:Set(@[ @"audio", @"textures" ]) search:[SKModsList searchTextWithTitle:@"Gamma" file:@"c.zip" author:@"" description:@"" tags:@[ @"audio", @"textures" ]]],
        ];
        CHECK([SKModsList shown:items status:SKModsStatusAll tag:@"" query:@""].count == 3, "all");
        CHECK([SKModsList shown:items status:SKModsStatusEnabled tag:@"" query:@""].count == 2, "enabled");
        CHECK([SKModsList shown:items status:SKModsStatusDisabled tag:@"" query:@""].count == 1, "disabled");
        CHECK([SKModsList shown:items status:SKModsStatusWarnings tag:@"audio" query:@""].count == 2, "warnings of one type");
        CHECK([SKModsList shown:items status:SKModsStatusAll tag:@"" query:@"  ADA "].count == 1, "search is trimmed and case-blind, looks at the author");
        CHECK([SKModsList shown:items status:SKModsStatusEnabled tag:@"audio" query:@"gam"].count == 1, "all three filters together");
        CHECK([SKModsList effectiveStatus:@[ items[0] ] status:SKModsStatusWarnings] == SKModsStatusAll, "Warnings with none falls back to All");
        CHECK([[SKModsList effectiveTag:@[ items[0] ] tag:@"audio"] isEqual:@""], "a type nobody has falls back");
        CHECK(![SKModsList isFilteringStatus:SKModsStatusAll tag:@"" query:@"  "] && [SKModsList isFilteringStatus:SKModsStatusAll tag:@"" query:@"x"], "is filtering");
        CHECK([[SKModsList tagsPresent:items] isEqualToArray:(@[ @"textures", @"audio" ])], "types in a fixed order");
    }
    printf(failures ? "%d test(s) failed\n" : "all mods tests passed\n", failures);
    return failures ? 1 : 0;
}
