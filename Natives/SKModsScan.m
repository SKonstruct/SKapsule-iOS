#import "SKModsScan.h"
#import "SKEntryName.h"
#import "SKModOrder.h"
#import "SKModsState.h"
#import "SKZipUtils.h"

static const NSUInteger kMaxEntries = 50000;
static const NSUInteger kMaxJsonBytes = 1 << 20;
static const NSUInteger kMaxImageBytes = 512 * 1024;
static const NSInteger kMaxImageSide = 1024;

@implementation SKModsWarning
+ (instancetype)kind:(SKModsWarningKind)kind text:(NSString *)text count:(NSInteger)count {
    SKModsWarning *w = [[SKModsWarning alloc] init];
    w->_warningKind = kind;
    w->_text = [text copy];
    w->_count = count;
    return w;
}
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:SKModsWarning.class]) return NO;
    SKModsWarning *w = o;
    return w->_warningKind == _warningKind && [w->_text isEqualToString:_text] && w->_count == _count;
}
- (NSUInteger)hash {
    return _warningKind ^ _text.hash ^ (NSUInteger)_count;
}
@end

@implementation SKModsInfo {
@public
    NSString *_name, *_modDescription, *_author, *_version, *_type, *_pxVersion, *_icon;
    NSDictionary *_locale;
}
@synthesize name = _name, modDescription = _modDescription, author = _author, version = _version, type = _type,
            pxVersion = _pxVersion, icon = _icon, locale = _locale;
- (BOOL)isClass {
    return _type != nil && [_type caseInsensitiveCompare:@"class"] == NSOrderedSame;
}
- (NSInteger)localeChanges {
    NSInteger n = 0;
    for (NSDictionary *b in _locale.allValues) n += b.count;
    return n;
}
@end

@implementation SKModsPart {
@public
    NSString *_label;
    SKModsInfo *_info;
    NSArray<NSString *> *_files;
    NSInteger _protectedLeft;
    BOOL _badModJson;
}
@synthesize label = _label, info = _info, files = _files, protectedLeft = _protectedLeft, badModJson = _badModJson;
- (BOOL)isClass {
    return _info.isClass;
}
- (BOOL)allUnderRsrc {
    if (self.isClass || _files.count == 0) return NO;
    for (NSString *f in _files) if (![f hasPrefix:@"rsrc/"]) return NO;
    return YES;
}
@end

@implementation SKModsScanned {
@public
    NSString *_file;
    unsigned long long _size;
    BOOL _modpack;
    SKModsInfo *_info;
    NSArray<SKModsPart *> *_parts;
    NSArray<NSString *> *_tags;
    NSInteger _files;
    NSArray<SKModsWarning *> *_warnings;
    NSString *_imageEntry;
    BOOL _incompatible;
}
@synthesize file = _file, size = _size, modpack = _modpack, info = _info, parts = _parts, tags = _tags, files = _files,
            warnings = _warnings, imageEntry = _imageEntry, incompatible = _incompatible;
- (NSString *)title {
    NSString *n = [_info.name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return n.length ? _info.name : [SKModsScan stemOfFileName:_file];
}
- (BOOL)holdsChanges {
    for (SKModsPart *p in _parts) if (p.files.count > 0 || p.info.localeChanges > 0) return YES;
    return NO;
}
@end

@implementation SKModsUnusable {
@public
    NSString *_detail;
}
@synthesize detail = _detail;
@end

@implementation SKModsConflict {
@public
    NSString *_loser, *_winner;
    NSInteger _count;
}
@synthesize loser = _loser, winner = _winner, count = _count;
@end

static BOOL SKIsMetadata(NSString *name) {
    NSString *base = name.lastPathComponent;
    return [base isEqualToString:@"mod.json"] || [base isEqualToString:@"mod.png"];
}

static NSUInteger SKSlashes(NSString *s) {
    return [s componentsSeparatedByString:@"/"].count - 1;
}

/// The `mod.json` entry of a plain mod: the root one, else one folder down, else any.
static NSString *SKInfoEntry(NSArray<NSString *> *names) {
    if ([names containsObject:@"mod.json"]) return @"mod.json";
    for (NSString *n in names) if ([n hasSuffix:@"/mod.json"] && SKSlashes(n) == 1) return n;
    for (NSString *n in names) if ([n hasSuffix:@"/mod.json"]) return n;
    return nil;
}

static NSString *SKOptString(id o) {
    if ([o isKindOfClass:NSString.class]) return [o length] ? o : nil;
    if ([o isKindOfClass:NSNumber.class]) return [o stringValue];
    return nil;
}

static SKModsInfo *SKParseInfo(NSData *bytes, BOOL *bad) {
    SKModsInfo *info = [[SKModsInfo alloc] init];
    info->_locale = @{};
    *bad = NO;
    if (!bytes) return info;
    NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
    if ([text hasPrefix:@"﻿"]) text = [text substringFromIndex:1];
    id root = text ? [NSJSONSerialization JSONObjectWithData:[[SKZipUtils stripTrailingCommas:text] dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class]) {
        *bad = YES;
        return info;
    }
    NSDictionary *o = [root[@"mod"] isKindOfClass:NSDictionary.class] ? root[@"mod"] : root;
    info->_name = SKOptString(o[@"name"]);
    info->_modDescription = SKOptString(o[@"description"]);
    info->_author = SKOptString(o[@"author"]);
    info->_version = SKOptString(o[@"version"]);
    info->_type = SKOptString(o[@"type"]);
    info->_pxVersion = SKOptString(o[@"pxVersion"]);
    info->_icon = SKOptString(o[@"icon"]) ?: SKOptString(o[@"image"]);
    NSMutableDictionary *locale = [NSMutableDictionary dictionary];
    id l = o[@"locale"];
    if ([l isKindOfClass:NSDictionary.class]) {
        for (NSString *bundle in l) {
            NSDictionary *b = l[bundle];
            if (![b isKindOfClass:NSDictionary.class]) {
                *bad = YES;
                return [[SKModsInfo alloc] init];
            }
            NSMutableDictionary *entries = [NSMutableDictionary dictionary];
            for (NSString *k in b) {
                id v = b[k];
                NSString *s = [v isKindOfClass:NSString.class] ? v : ([v isKindOfClass:NSNumber.class] ? [v stringValue] : nil);
                if (!s) {
                    *bad = YES;
                    return [[SKModsInfo alloc] init];
                }
                entries[k] = s;
            }
            locale[bundle] = entries;
        }
    }
    info->_locale = locale;
    return info;
}

static NSArray<NSString *> *SKApplicable(NSArray<NSString *> *names, NSSet<NSString *> *prot) {
    NSMutableArray *out = [NSMutableArray array];
    NSSet *none = [NSSet set];
    for (NSString *n in names) {
        if ([n hasSuffix:@"/"] || SKIsMetadata(n)) continue;
        NSString *norm = SKNormalizedEntryName(n);
        if ([prot containsObject:norm]) continue;
        if ([SKModOrder filesWrittenInEntryNames:@[ n ] protectedFiles:none] != 1) continue;
        [out addObject:norm];
    }
    return out;
}

static NSInteger SKProtectedCount(NSArray<NSString *> *names, NSSet<NSString *> *prot) {
    NSInteger c = 0;
    for (NSString *n in names) if (![n hasSuffix:@"/"] && !SKIsMetadata(n) && [prot containsObject:SKNormalizedEntryName(n)]) c++;
    return c;
}

static NSString *SKExtension(NSString *path) {
    NSString *base = path.lastPathComponent;
    NSRange dot = [base rangeOfString:@"." options:NSBackwardsSearch];
    return dot.location == NSNotFound ? @"" : [base substringFromIndex:dot.location + 1].lowercaseString;
}

@implementation SKModsScan

+ (NSArray<NSString *> *)allTagIds {
    return @[ @"modpack", @"code", @"textures", @"audio", @"text", @"resources" ];
}

+ (NSString *)stemOfFileName:(NSString *)fileName {
    NSRange dot = [fileName rangeOfString:@"." options:NSBackwardsSearch];
    return dot.location == NSNotFound || dot.location == 0 ? fileName : [fileName substringToIndex:dot.location];
}

/// Entry names of one archive, nil when unreadable or over the cap.
static NSArray<NSString *> *SKNames(NSString *path, BOOL *tooMany) {
    NSMutableArray *names = [NSMutableArray array];
    *tooMany = NO;
    BOOL ok = [SKZipUtils enumerateZip:path
        matching:^BOOL(NSString *n) {
          [names addObject:n];
          return NO;
        }
        usingBlock:^BOOL(NSString *n, NSData *d) { return YES; }];
    if (!ok) return nil;
    if (names.count > kMaxEntries) *tooMany = YES;
    return names;
}

static NSData *SKReadEntry(NSString *path, NSString *entry, NSUInteger limit) {
    __block NSData *out = nil;
    [SKZipUtils enumerateZip:path
        matching:^BOOL(NSString *n) { return [n isEqualToString:entry]; }
        usingBlock:^BOOL(NSString *n, NSData *d) {
          if (d.length <= limit) out = d;
          return NO;
        }];
    return out;
}

+ (SKModsScanned *)scanFile:(NSString *)path gameVersion:(NSString *)gameVersion protectedFiles:(NSSet<NSString *> *)prot
                    problem:(SKModsUnusable **)problem {
    NSString *file = path.lastPathComponent;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    unsigned long long size = attrs.fileSize;
    SKModsUnusable *(^unusable)(NSString *) = ^SKModsUnusable *(NSString *why) {
      SKModsUnusable *u = [[SKModsUnusable alloc] init];
      u->_detail = why;
      return u;
    };
    BOOL tooMany;
    NSArray<NSString *> *names = SKNames(path, &tooMany);
    if (!names) {
        if (problem) *problem = unusable(@"not a readable archive");
        return nil;
    }
    if (tooMany) {
        if (problem) *problem = unusable([NSString stringWithFormat:@"more than %lu entries", (unsigned long)kMaxEntries]);
        return nil;
    }
    BOOL modpack = [SKModsStore isModpack:file];
    NSString *infoEntry = SKInfoEntry(names);
    BOOL jsonBad = NO;
    SKModsInfo *info = SKParseInfo(infoEntry ? SKReadEntry(path, infoEntry, kMaxJsonBytes) : nil, &jsonBad);
    NSMutableArray<SKModsPart *> *parts = [NSMutableArray array];
    NSMutableArray<NSString *> *skipped = [NSMutableArray array];
    if (modpack) {
        for (NSString *inner in names) {
            if ([inner containsString:@"/"] || ![inner hasSuffix:@".zip"]) continue;
            SKModsPart *part = [self partOfInner:inner inArchive:path protectedFiles:prot];
            if (part) [parts addObject:part];
            else [skipped addObject:inner];
        }
    } else {
        SKModsPart *p = [[SKModsPart alloc] init];
        p->_label = file;
        p->_info = info;
        p->_files = SKApplicable(names, prot);
        p->_protectedLeft = SKProtectedCount(names, prot);
        p->_badModJson = jsonBad;
        [parts addObject:p];
    }
    SKModsScanned *m = [[SKModsScanned alloc] init];
    m->_file = file;
    m->_size = size;
    m->_modpack = modpack;
    m->_info = info;
    m->_parts = parts;
    NSMutableArray<SKModsWarning *> *warnings = [NSMutableArray array];
    void (^add)(SKModsWarning *) = ^(SKModsWarning *w) { if (![warnings containsObject:w]) [warnings addObject:w]; };
    if (jsonBad) add([SKModsWarning kind:SKModsWarningBadModJson text:@"" count:0]);
    for (NSString *s in skipped) add([SKModsWarning kind:SKModsWarningPartSkipped text:s count:0]);
    BOOL incompatible = NO;
    NSInteger total = 0;
    for (SKModsPart *p in parts) {
        total += p.files.count;
        if (p.isClass && ![self info:p.info compatibleWithGameVersion:gameVersion]) {
            incompatible = YES;
            add([SKModsWarning kind:SKModsWarningIncompatible text:p.info.pxVersion ?: @"" count:0]);
        }
        if (modpack && p.badModJson) add([SKModsWarning kind:SKModsWarningBadModJson text:p.label count:0]);
        if (p.protectedLeft > 0) add([SKModsWarning kind:SKModsWarningProtectedLeftOut text:@"" count:p.protectedLeft]);
        if (p.allUnderRsrc) add([SKModsWarning kind:SKModsWarningAllUnderRsrc text:@"" count:0]);
    }
    m->_files = total;
    m->_warnings = warnings;
    m->_incompatible = incompatible;
    m->_tags = [self tagsOfModpack:modpack info:info parts:parts];
    m->_imageEntry = [self imageEntryIn:names info:info];
    return m;
}

+ (SKModsPart *)partOfInner:(NSString *)inner inArchive:(NSString *)path protectedFiles:(NSSet<NSString *> *)prot {
    NSData *data = SKReadEntry(path, inner, NSUIntegerMax);
    if (!data) return nil;
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"scan-%@.zip", NSUUID.UUID.UUIDString]];
    if (![data writeToFile:tmp atomically:NO]) return nil;
    BOOL many;
    NSArray *names = SKNames(tmp, &many);
    NSData *json = nil;
    if (names.count && !many) {
        for (NSString *n in names) {
            if ([n hasSuffix:@"/"]) continue;
            if ([n isEqualToString:@"mod.json"] || ([n hasSuffix:@"/mod.json"] && SKSlashes(n) == 1)) {
                json = SKReadEntry(tmp, n, kMaxJsonBytes);
                break;
            }
        }
    }
    [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
    if (!names.count || many) return nil;  // garbage reads as an archive with no entries
    BOOL bad;
    SKModsPart *p = [[SKModsPart alloc] init];
    p->_label = inner;
    p->_info = SKParseInfo(json, &bad);
    p->_files = SKApplicable(names, prot);
    p->_protectedLeft = SKProtectedCount(names, prot);
    p->_badModJson = bad;
    return p;
}

+ (BOOL)info:(SKModsInfo *)info compatibleWithGameVersion:(NSString *)gameVersion {
    return info.pxVersion.length == 0 || gameVersion.length == 0 ||
           [info.pxVersion caseInsensitiveCompare:gameVersion] == NSOrderedSame;
}

+ (NSArray<NSString *> *)tagsOfModpack:(BOOL)modpack info:(SKModsInfo *)info parts:(NSArray<SKModsPart *> *)parts {
    NSSet *image = [NSSet setWithObjects:@"png", @"jpg", @"jpeg", @"tga", @"dds", @"bmp", @"gif", nil];
    NSSet *sound = [NSSet setWithObjects:@"ogg", @"wav", @"mp3", @"mid", @"midi", nil];
    NSMutableSet *tags = [NSMutableSet set];
    if (modpack) {
        [tags addObject:@"modpack"];
        if (info.localeChanges > 0) [tags addObject:@"text"];
    }
    for (SKModsPart *p in parts) {
        if (p.isClass) [tags addObject:@"code"];
        if (p.info.localeChanges > 0) [tags addObject:@"text"];
        if (p.isClass) continue;
        BOOL other = NO;
        for (NSString *f in p.files) {
            NSString *ext = SKExtension(f);
            if ([image containsObject:ext]) [tags addObject:@"textures"];
            else if ([sound containsObject:ext]) [tags addObject:@"audio"];
            else other = YES;
        }
        if (other) [tags addObject:@"resources"];
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *t in self.allTagIds) if ([tags containsObject:t]) [out addObject:t];
    return out;
}

static BOOL SKPlainRelative(NSString *n) {
    if (n.length == 0 || [n hasPrefix:@"/"] || [n containsString:@"\\"] || [n containsString:@":"]) return NO;
    for (NSString *p in [n componentsSeparatedByString:@"/"]) {
        if (p.length == 0 || [p isEqualToString:@".."] || [p isEqualToString:@"."]) return NO;
    }
    return YES;
}

+ (NSString *)imageEntryIn:(NSArray<NSString *> *)names info:(SKModsInfo *)info {
    if (info.icon) return (SKPlainRelative(info.icon) && [names containsObject:info.icon]) ? info.icon : nil;
    if ([names containsObject:@"mod.png"]) return @"mod.png";
    for (NSString *n in names) {
        if ([n hasSuffix:@"/mod.json"] && SKSlashes(n) == 1) {
            NSString *png = [[n substringToIndex:n.length - 8] stringByAppendingString:@"mod.png"];
            return [names containsObject:png] ? png : nil;
        }
    }
    return nil;
}

+ (NSData *)readImageFromFile:(NSString *)path mod:(SKModsScanned *)mod {
    if (!mod.imageEntry) return nil;
    NSData *bytes = SKReadEntry(path, mod.imageEntry, kMaxImageBytes);
    return bytes ? [self checkedImage:bytes] : nil;
}

+ (NSData *)checkedImage:(NSData *)data {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length;
    static const uint8_t png[8] = {0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
    if (n >= 24 && memcmp(b, png, 8) == 0) {
        uint32_t w = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
        uint32_t h = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
        return (w >= 1 && w <= kMaxImageSide && h >= 1 && h <= kMaxImageSide) ? data : nil;
    }
    if (n > 4 && b[0] == 0xFF && b[1] == 0xD8) {
        NSUInteger i = 2;
        while (i + 9 < n) {
            if (b[i] != 0xFF) { i++; continue; }
            uint8_t marker = b[i + 1];
            if (marker == 0xFF) { i++; continue; }
            if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) { i += 2; continue; }
            NSUInteger len = (b[i + 2] << 8) | b[i + 3];
            if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
                NSInteger h = (b[i + 5] << 8) | b[i + 6], w = (b[i + 7] << 8) | b[i + 8];
                return (w >= 1 && w <= kMaxImageSide && h >= 1 && h <= kMaxImageSide) ? data : nil;
            }
            if (len < 2) return nil;
            i += 2 + len;
        }
    }
    return nil;
}

+ (NSArray<SKModsConflict *> *)conflicts:(NSArray<SKModsScanned *> *)mods {
    // key "c|file" or "r|file": a class and a resource of the same name are different files.
    NSMutableDictionary<NSString *, NSMutableArray<NSNumber *> *> *writers = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < mods.count; i++) {
        for (SKModsPart *p in mods[i].parts) {
            for (NSString *f in p.files) {
                NSString *key = [(p.isClass ? @"c|" : @"r|") stringByAppendingString:f];
                NSMutableArray *list = writers[key];
                if (!list) writers[key] = list = [NSMutableArray array];
                if (list.count == 0 || [list.lastObject unsignedIntegerValue] != i) [list addObject:@(i)];
            }
        }
    }
    NSMutableDictionary<NSString *, NSNumber *> *pairs = [NSMutableDictionary dictionary];
    for (NSMutableArray<NSNumber *> *who in writers.allValues) {
        for (NSUInteger a = 0; a < who.count; a++)
            for (NSUInteger b = a + 1; b < who.count; b++) {
                NSString *k = [NSString stringWithFormat:@"%lu,%lu", (unsigned long)who[a].unsignedIntegerValue, (unsigned long)who[b].unsignedIntegerValue];
                pairs[k] = @(pairs[k].integerValue + 1);
            }
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *k in [pairs.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *x, NSString *y) {
           NSArray *a = [x componentsSeparatedByString:@","], *b = [y componentsSeparatedByString:@","];
           NSInteger a0 = [a[0] integerValue], b0 = [b[0] integerValue];
           if (a0 != b0) return a0 < b0 ? NSOrderedAscending : NSOrderedDescending;
           NSInteger a1 = [a[1] integerValue], b1 = [b[1] integerValue];
           return a1 < b1 ? NSOrderedAscending : (a1 > b1 ? NSOrderedDescending : NSOrderedSame);
         }]) {
        NSArray *ij = [k componentsSeparatedByString:@","];
        SKModsConflict *c = [[SKModsConflict alloc] init];
        c->_loser = mods[[ij[0] integerValue]].file;
        c->_winner = mods[[ij[1] integerValue]].file;
        c->_count = pairs[k].integerValue;
        [out addObject:c];
    }
    return out;
}

+ (NSDictionary<NSString *, NSArray<SKModsWarning *> *> *)conflictWarningsForMods:(NSArray<SKModsScanned *> *)mods
                                                                        conflicts:(NSArray<SKModsConflict *> *)conflicts {
    NSMutableDictionary *title = [NSMutableDictionary dictionary];
    for (SKModsScanned *m in mods) title[m.file] = m.title;
    NSMutableDictionary<NSString *, NSMutableArray *> *out = [NSMutableDictionary dictionary];
    void (^put)(NSString *, SKModsWarning *) = ^(NSString *file, SKModsWarning *w) {
      NSMutableArray *list = out[file];
      if (!list) out[file] = list = [NSMutableArray array];
      [list addObject:w];
    };
    for (SKModsConflict *c in conflicts) {
        put(c.loser, [SKModsWarning kind:SKModsWarningOverriddenBy text:title[c.winner] ?: @"" count:c.count]);
        put(c.winner, [SKModsWarning kind:SKModsWarningOverrides text:title[c.loser] ?: @"" count:c.count]);
    }
    return out;
}

@end
