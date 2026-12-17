#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What the Mods page knows about a mod file, read from the archive and never trusted. The rules are SKradle's
/// (`core::mods::{model,tags,list}`) as far as the apply pipeline follows them, and the same as Android's `ModsScan.kt`:
/// only what apply would write counts (metadata, protected game files and paths leaving the root are not files), a
/// modpack's mods are its top-level `.zip` entries, and a class mod built for another game version is skipped.
/// Foundation + SKZipUtils, host-tested.

typedef NS_ENUM(NSInteger, SKModsWarningKind) {
    SKModsWarningUnreadable,
    SKModsWarningIncompatible,
    SKModsWarningPartSkipped,
    SKModsWarningProtectedLeftOut,
    SKModsWarningAllUnderRsrc,
    SKModsWarningBadModJson,
    SKModsWarningOverrides,
    SKModsWarningOverriddenBy,
};

/// `text` is the other mod's title, the game version it needs, or the skipped part; `count` the files involved.
@interface SKModsWarning : NSObject
@property (nonatomic, readonly) SKModsWarningKind warningKind;
@property (nonatomic, readonly, copy) NSString *text;
@property (nonatomic, readonly) NSInteger count;
+ (instancetype)kind:(SKModsWarningKind)kind text:(NSString *)text count:(NSInteger)count;
@end

@interface SKModsInfo : NSObject
@property (nonatomic, readonly, copy, nullable) NSString *name, *modDescription, *author, *version, *type, *pxVersion, *icon;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *locale;
@property (nonatomic, readonly) BOOL isClass;
@property (nonatomic, readonly) NSInteger localeChanges;
@end

@interface SKModsPart : NSObject
@property (nonatomic, readonly, copy) NSString *label;
@property (nonatomic, readonly, strong) SKModsInfo *info;
/// What apply writes, normalised.
@property (nonatomic, readonly, copy) NSArray<NSString *> *files;
@property (nonatomic, readonly) NSInteger protectedLeft;
@property (nonatomic, readonly) BOOL badModJson;
@property (nonatomic, readonly) BOOL isClass;
@property (nonatomic, readonly) BOOL allUnderRsrc;
@end

@interface SKModsScanned : NSObject
@property (nonatomic, readonly, copy) NSString *file;
@property (nonatomic, readonly) unsigned long long size;
@property (nonatomic, readonly) BOOL modpack;
@property (nonatomic, readonly, strong) SKModsInfo *info;
@property (nonatomic, readonly, copy) NSArray<SKModsPart *> *parts;
/// Tag ids in a fixed order: modpack, code, textures, audio, text, resources.
@property (nonatomic, readonly, copy) NSArray<NSString *> *tags;
@property (nonatomic, readonly) NSInteger files;
@property (nonatomic, readonly, copy) NSArray<SKModsWarning *> *warnings;
@property (nonatomic, readonly, copy, nullable) NSString *imageEntry;
@property (nonatomic, readonly) BOOL incompatible;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly) BOOL holdsChanges;
@end

/// Why a file cannot be used; `detail` is for a log.
@interface SKModsUnusable : NSObject
@property (nonatomic, readonly, copy) NSString *detail;
@end

@interface SKModsConflict : NSObject
@property (nonatomic, readonly, copy) NSString *loser, *winner;
@property (nonatomic, readonly) NSInteger count;
@end

@interface SKModsScan : NSObject
+ (NSArray<NSString *> *)allTagIds;
+ (NSString *)stemOfFileName:(NSString *)fileName;
/// nil with `problem` set when the file cannot be used. `protectedFiles` are lowercase normalised game files.
+ (nullable SKModsScanned *)scanFile:(NSString *)path
                         gameVersion:(nullable NSString *)gameVersion
                      protectedFiles:(NSSet<NSString *> *)protectedFiles
                             problem:(SKModsUnusable *_Nullable *_Nullable)problem;
+ (BOOL)info:(SKModsInfo *)info compatibleWithGameVersion:(nullable NSString *)gameVersion;
/// The checked picture bytes (PNG or JPEG by header, at most 1024 square, at most 512 KiB) or nil.
+ (nullable NSData *)readImageFromFile:(NSString *)path mod:(SKModsScanned *)mod;
+ (nullable NSData *)checkedImage:(NSData *)bytes;
/// The files two enabled mods both change, per pair, from scans in apply order (later wins).
+ (NSArray<SKModsConflict *> *)conflicts:(NSArray<SKModsScanned *> *)inApplyOrder;
/// Overrides / overridden-by warnings per file name.
+ (NSDictionary<NSString *, NSArray<SKModsWarning *> *> *)conflictWarningsForMods:(NSArray<SKModsScanned *> *)mods
                                                                        conflicts:(NSArray<SKModsConflict *> *)conflicts;
@end

NS_ASSUME_NONNULL_END
