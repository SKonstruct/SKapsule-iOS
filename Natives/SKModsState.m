#import "SKModsState.h"
#import "SKModOrder.h"
#import <stdio.h>

NSString *const SKModsStateFile = @".skapsule-mods.json";
NSString *const SKModsPackPreset = @"SirDank's Modpack";
NSString *const SKModsErrorDomain = @"SKModsErrorDomain";

static const NSUInteger kMaxStateBytes = 1024 * 1024;
static const NSUInteger kMaxPresetName = 60;

static NSError *SKModsErr(SKModsError code, NSString *detail) {
    return [NSError errorWithDomain:SKModsErrorDomain code:code userInfo:detail ? @{NSLocalizedDescriptionKey : detail} : nil];
}

static NSArray<NSString *> *SKSorted(NSSet<NSString *> *set) {
    return [set.allObjects sortedArrayUsingSelector:@selector(compare:)];
}

@implementation SKModsPreset
- (instancetype)initWithName:(NSString *)name builtin:(BOOL)builtin files:(NSSet<NSString *> *)files {
    if ((self = [super init])) {
        _name = [name copy];
        _builtin = builtin;
        _files = [files copy];
    }
    return self;
}
@end

@implementation SKModsState

- (instancetype)initWithDisabled:(NSSet<NSString *> *)disabled
                           order:(NSArray<NSString *> *)order
                        autoSort:(NSNumber *)autoSort
                         presets:(NSDictionary<NSString *, NSArray<NSString *> *> *)presets {
    if ((self = [super init])) {
        _disabled = [disabled copy];
        _order = [order copy];
        _autoSort = autoSort;
        _presets = [presets copy];
    }
    return self;
}

- (instancetype)init {
    return [self initWithDisabled:[NSSet set] order:@[] autoSort:nil presets:@{}];
}

- (BOOL)isAuto {
    return _autoSort ? _autoSort.boolValue : _order.count == 0;
}

- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:SKModsState.class]) return NO;
    SKModsState *o = other;
    return [_disabled isEqualToSet:o.disabled] && [_order isEqualToArray:o.order] &&
           ((_autoSort == nil && o.autoSort == nil) || [_autoSort isEqual:o.autoSort]) &&
           [_presets isEqualToDictionary:o.presets];
}

- (NSUInteger)hash {
    return _disabled.hash ^ _order.hash ^ _presets.hash;
}

- (SKModsState *)withEnabled:(NSArray<NSString *> *)files on:(BOOL)on {
    NSMutableSet *next = [_disabled mutableCopy];
    if (on) [next minusSet:[NSSet setWithArray:files]];
    else [next addObjectsFromArray:files];
    return [[SKModsState alloc] initWithDisabled:next order:_order autoSort:_autoSort presets:_presets];
}

- (SKModsState *)forget:(NSString *)file {
    NSMutableSet *off = [_disabled mutableCopy];
    [off removeObject:file];
    NSMutableArray *order = [_order mutableCopy];
    [order removeObject:file];
    NSMutableDictionary *presets = [NSMutableDictionary dictionary];
    [_presets enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSArray<NSString *> *files, BOOL *stop) {
      NSMutableArray *kept = [files mutableCopy];
      [kept removeObject:file];
      presets[name] = kept;
    }];
    return [[SKModsState alloc] initWithDisabled:off order:order autoSort:_autoSort presets:presets];
}

- (SKModsState *)moved:(NSArray<NSString *> *)shown file:(NSString *)file to:(NSInteger)to error:(NSError **)error {
    NSUInteger from = [shown indexOfObject:file];
    if (from == NSNotFound) {
        if (error) *error = SKModsErr(SKModsErrorNoSuchMod, nil);
        return nil;
    }
    NSMutableArray *names = [shown mutableCopy];
    [names removeObjectAtIndex:from];
    NSInteger at = MAX(0, MIN(to, (NSInteger)names.count));
    [names insertObject:file atIndex:at];
    return [[SKModsState alloc] initWithDisabled:_disabled order:names autoSort:@NO presets:_presets];
}

- (SKModsState *)withAutoSort:(BOOL)on shown:(NSArray<NSString *> *)shown {
    if (!on && self.isAuto) return [[SKModsState alloc] initWithDisabled:_disabled order:shown autoSort:@NO presets:_presets];
    return [[SKModsState alloc] initWithDisabled:_disabled order:_order autoSort:@(on) presets:_presets];
}

- (SKModsState *)withPresets:(NSDictionary *)presets {
    return [[SKModsState alloc] initWithDisabled:_disabled order:_order autoSort:_autoSort presets:presets];
}

- (SKModsState *)savedPreset:(NSString *)name enabledNow:(NSSet<NSString *> *)enabledNow
                       saved:(NSString **)saved error:(NSError **)error {
    NSString *clean = [SKModsStore cleanPresetName:name error:error];
    if (!clean) return nil;
    NSMutableDictionary *next = [_presets mutableCopy];
    next[clean] = SKSorted(enabledNow);
    if (saved) *saved = clean;
    return [self withPresets:next];
}

- (SKModsState *)renamedPreset:(NSString *)from to:(NSString *)to error:(NSError **)error {
    NSString *clean = [SKModsStore cleanPresetName:to error:error];
    if (!clean) return nil;
    NSArray *files = _presets[from];
    if (!files) {
        if (error) *error = SKModsErr(SKModsErrorNoSuchPreset, nil);
        return nil;
    }
    if (![from isEqualToString:clean] && _presets[clean]) {
        if (error) *error = SKModsErr(SKModsErrorNameTaken, nil);
        return nil;
    }
    NSMutableDictionary *next = [_presets mutableCopy];
    [next removeObjectForKey:from];
    next[clean] = files;
    return [self withPresets:next];
}

- (SKModsState *)deletedPreset:(NSString *)name error:(NSError **)error {
    if (!_presets[name]) {
        if (error) *error = SKModsErr([name isEqualToString:SKModsPackPreset] ? SKModsErrorBuiltin : SKModsErrorNoSuchPreset, nil);
        return nil;
    }
    NSMutableDictionary *next = [_presets mutableCopy];
    [next removeObjectForKey:name];
    return [self withPresets:next];
}

- (NSArray<SKModsPreset *> *)presetListPresent:(NSSet<NSString *> *)present synced:(NSSet<NSString *> *)synced {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *pack = [synced mutableCopy];
    [pack intersectSet:present];
    if (pack.count) [out addObject:[[SKModsPreset alloc] initWithName:SKModsPackPreset builtin:YES files:pack]];
    for (NSString *name in [_presets.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSMutableSet *files = [NSMutableSet setWithArray:_presets[name]];
        [files intersectSet:present];
        [out addObject:[[SKModsPreset alloc] initWithName:name builtin:NO files:files]];
    }
    return out;
}

- (NSSet<NSString *> *)enabledNow:(NSSet<NSString *> *)present {
    NSMutableSet *on = [present mutableCopy];
    [on minusSet:_disabled];
    return on;
}

- (NSString *)currentPresetPresent:(NSSet<NSString *> *)present synced:(NSSet<NSString *> *)synced {
    NSSet *now = [self enabledNow:present];
    for (SKModsPreset *p in [self presetListPresent:present synced:synced]) {
        if ([p.files isEqualToSet:now]) return p.name;
    }
    return nil;
}

- (SKModsState *)withPreset:(NSString *)name present:(NSSet<NSString *> *)present synced:(NSSet<NSString *> *)synced
                      error:(NSError **)error {
    SKModsPreset *found = nil;
    for (SKModsPreset *p in [self presetListPresent:present synced:synced]) {
        if ([p.name isEqualToString:name]) {
            found = p;
            break;
        }
    }
    if (!found) {
        if (error) *error = SKModsErr(SKModsErrorNoSuchPreset, nil);
        return nil;
    }
    NSMutableSet *off = [_disabled mutableCopy];
    for (NSString *f in present) {
        if ([found.files containsObject:f]) [off removeObject:f];
        else [off addObject:f];
    }
    return [[SKModsState alloc] initWithDisabled:off order:_order autoSort:_autoSort presets:_presets];
}

@end

@implementation SKModsStore

+ (NSString *)cleanPresetName:(NSString *)name error:(NSError **)error {
    NSString *clean = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSUInteger points = [clean lengthOfBytesUsingEncoding:NSUTF32StringEncoding] / 4;
    BOOL control = NO;
    for (NSUInteger i = 0; i < clean.length; i++) {
        unichar c = [clean characterAtIndex:i];
        if (c < 0x20 || (c >= 0x7F && c <= 0x9F)) control = YES;
    }
    if (clean.length == 0 || points > kMaxPresetName || control) {
        if (error) *error = SKModsErr(SKModsErrorNameInvalid, nil);
        return nil;
    }
    if ([clean caseInsensitiveCompare:SKModsPackPreset] == NSOrderedSame) {
        if (error) *error = SKModsErr(SKModsErrorNameIsPack, nil);
        return nil;
    }
    return clean;
}

+ (BOOL)isModFileName:(NSString *)name {
    if (name.length == 0 || [name hasPrefix:@"."]) return NO;
    if ([name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\\0"]].location != NSNotFound) return NO;
    NSString *lower = name.lowercaseString;
    return [lower hasSuffix:@".zip"] || [lower hasSuffix:@".jar"] || [lower hasSuffix:@".modpack"];
}

+ (BOOL)isModpack:(NSString *)name {
    return [name.lowercaseString hasSuffix:@".modpack"];
}

+ (NSArray<NSString *> *)modFileNamesInDirectory:(NSString *)dir {
    NSMutableArray *out = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:dir error:nil] ?: @[]) {
        if (![self isModFileName:name]) continue;
        NSDictionary *attrs = [fm attributesOfItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];
        if ([attrs.fileType isEqualToString:NSFileTypeRegular]) [out addObject:name];
    }
    return [out sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
      NSComparisonResult r = [a.lowercaseString compare:b.lowercaseString options:NSLiteralSearch];
      return r != NSOrderedSame ? r : [a compare:b options:NSLiteralSearch];
    }];
}

+ (NSArray<NSString *> *)names:(NSArray<NSString *> *)names inChosenOrder:(NSArray<NSString *> *)order {
    NSMutableArray *left = [names mutableCopy];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:names.count];
    for (NSString *wanted in order) {
        NSUInteger i = [left indexOfObject:wanted];
        if (i != NSNotFound) {
            [out addObject:wanted];
            [left removeObjectAtIndex:i];
        }
    }
    [out addObjectsFromArray:left];
    return out;
}

+ (SKModsState *)readFromDirectory:(NSString *)dir error:(NSError **)error {
    NSString *path = [dir stringByAppendingPathComponent:SKModsStateFile];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:path]) return [[SKModsState alloc] init];
    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
    if (![attrs.fileType isEqualToString:NSFileTypeRegular] || attrs.fileSize > kMaxStateBytes) {
        if (error) *error = SKModsErr(SKModsErrorDamaged, @"the mods state file cannot be used");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) {
        if (error) *error = SKModsErr(SKModsErrorDamaged, @"the mods state file cannot be read");
        return nil;
    }
    return [self parseData:data error:error];
}

static NSArray<NSString *> *SKStringList(id value, BOOL *ok) {
    if (value == nil || value == NSNull.null) return @[];
    if (![value isKindOfClass:NSArray.class]) {
        *ok = NO;
        return @[];
    }
    for (id v in value) {
        if (![v isKindOfClass:NSString.class]) {
            *ok = NO;
            return @[];
        }
    }
    return value;
}

+ (SKModsState *)parseData:(NSData *)data error:(NSError **)error {
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    __block BOOL ok = [root isKindOfClass:NSDictionary.class];
    NSArray *disabled = @[], *order = @[];
    NSNumber *autoSort = nil;
    NSMutableDictionary *presets = [NSMutableDictionary dictionary];
    if (ok) {
        disabled = SKStringList(root[@"disabled"], &ok);
        order = SKStringList(root[@"order"], &ok);
        id a = root[@"auto_sort"];
        if (a && a != NSNull.null) {
            if ([a isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)a) == CFBooleanGetTypeID()) autoSort = a;
            else ok = NO;
        }
        id p = root[@"presets"];
        if (p && p != NSNull.null) {
            if (![p isKindOfClass:NSDictionary.class]) ok = NO;
            else
                [p enumerateKeysAndObjectsUsingBlock:^(NSString *name, id files, BOOL *stop) {
                  if (![files isKindOfClass:NSArray.class]) {
                      ok = NO;
                      return;
                  }
                  presets[name] = SKSorted([NSSet setWithArray:SKStringList(files, &ok)]);
                }];
        }
    }
    if (!ok) {
        if (error) *error = SKModsErr(SKModsErrorDamaged, @"the mods state file is damaged");
        return nil;
    }
    return [[SKModsState alloc] initWithDisabled:[NSSet setWithArray:disabled] order:order autoSort:autoSort presets:presets];
}

+ (NSData *)serialize:(SKModsState *)state {
    NSMutableDictionary *root = [NSMutableDictionary dictionary];
    root[@"disabled"] = SKSorted(state.disabled);
    if (state.order.count) root[@"order"] = state.order;
    if (state.autoSort) root[@"auto_sort"] = state.autoSort;
    if (state.presets.count) root[@"presets"] = state.presets;
    NSData *json = [NSJSONSerialization dataWithJSONObject:root
                                                   options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys |
                                                           NSJSONWritingWithoutEscapingSlashes
                                                     error:nil];
    NSMutableData *out = [json mutableCopy];
    [out appendBytes:"\n" length:1];
    return out;
}

+ (BOOL)writeState:(SKModsState *)state toDirectory:(NSString *)dir error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSString *tmp = [dir stringByAppendingPathComponent:[SKModsStateFile stringByAppendingString:@".tmp"]];
    if (![[self serialize:state] writeToFile:tmp options:NSDataWritingAtomic error:error]) return NO;
    NSString *dest = [dir stringByAppendingPathComponent:SKModsStateFile];
    if (rename(tmp.fileSystemRepresentation, dest.fileSystemRepresentation) != 0) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    return YES;
}

+ (SKModsState *)updateDirectory:(NSString *)dir
                          change:(SKModsState *(^)(SKModsState *, NSError **))change
                           error:(NSError **)error {
    SKModsState *before = [self readFromDirectory:dir error:error];
    if (!before) return nil;
    SKModsState *after = change(before, error);
    if (!after) return nil;
    if (![after isEqual:before] && ![self writeState:after toDirectory:dir error:error]) return nil;
    return after;
}

+ (NSArray<NSString *> *)enabledNamesInApplyOrderForDirectory:(NSString *)dir
                                                 filesChanged:(NSInteger (^)(NSString *))filesChanged
                                                        error:(NSError **)error {
    SKModsState *state = [self readFromDirectory:dir error:error];
    if (!state) return nil;
    NSMutableArray *enabled = [NSMutableArray array];
    for (NSString *n in [self modFileNamesInDirectory:dir]) {
        if (![state.disabled containsObject:n]) [enabled addObject:n];
    }
    if (state.isAuto) return [SKModOrder optimalOrderOfNames:enabled filesChanged:filesChanged];
    return [self names:enabled inChosenOrder:state.order];
}

+ (NSString *)orderStampForDirectory:(NSString *)dir {
    SKModsState *state = [self readFromDirectory:dir error:nil];
    if (!state) return @"?";
    return state.isAuto ? @"" : [state.order componentsJoinedByString:@","];
}

@end
