#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Adding mod files to the mods folder, as SKradle's `mods::import` and Android's `ModsImport.kt`: each file is checked
/// first, copied to a hidden name, checked again (the source may change while it is read) and only then given its final
/// name. A name already in use gets a number (`Name (2).zip`); an existing mod is never overwritten. Foundation only.
extern const unsigned long long SKModsMaxFileBytes;

typedef NS_ENUM(NSInteger, SKModsWhy) {
    SKModsWhyNotAModFile,
    SKModsWhyHiddenName,
    SKModsWhyBadName,
    SKModsWhyTooLarge,
    SKModsWhyNotUsable,
    SKModsWhyEmptyModpack,
    SKModsWhyNoFiles,
    SKModsWhyUnreadable,
    SKModsWhyCopyFailed,
    SKModsWhyTooManySameName,
};

@interface SKModsImportResult : NSObject
/// nil when refused.
@property (nonatomic, readonly, copy, nullable) NSString *addedAs;
@property (nonatomic, readonly) BOOL renamed;
@property (nonatomic, readonly) BOOL refused;
@property (nonatomic, readonly) SKModsWhy why;
@end

@interface SKModsImport : NSObject
/// The checks that need only the name and size (`size` < 0 when unknown). Returns YES and sets `why` when refused.
+ (BOOL)refusesName:(NSString *)name size:(long long)size why:(SKModsWhy *)why;
+ (nullable NSNumber *)contentsRefusalForFile:(NSString *)path gameVersion:(nullable NSString *)gameVersion
                               protectedFiles:(NSSet<NSString *> *)protectedFiles;
/// `Name.zip`, `Name (2).zip`, ...
+ (NSString *)numbered:(NSString *)name n:(NSInteger)n;
+ (SKModsImportResult *)addToDirectory:(NSString *)modsDir
                                  name:(NSString *)name
                                  size:(long long)size
                           gameVersion:(nullable NSString *)gameVersion
                        protectedFiles:(NSSet<NSString *> *)protectedFiles
                                  open:(NSInputStream *_Nullable (^)(void))open;
@end

NS_ASSUME_NONNULL_END
