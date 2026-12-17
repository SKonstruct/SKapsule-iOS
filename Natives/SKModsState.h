#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Which mods are on, in what order, and the player's presets, kept in `.skapsule-mods.json` beside the mods. Same file
/// format and rules as Android's `ModsState.kt` and SKradle's `core::mods::list`; the shared fixtures keep them readable
/// by each other. A mod is on unless the file lists it under `disabled`. Foundation only, host-tested.
extern NSString *const SKModsStateFile;
extern NSString *const SKModsPackPreset;
extern NSString *const SKModsErrorDomain;

typedef NS_ENUM(NSInteger, SKModsError) {
    SKModsErrorDamaged = 1,
    SKModsErrorNameInvalid,
    SKModsErrorNameIsPack,
    SKModsErrorNameTaken,
    SKModsErrorNoSuchPreset,
    SKModsErrorNoSuchMod,
    SKModsErrorBuiltin,
};

@interface SKModsPreset : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) BOOL builtin;
@property (nonatomic, readonly, copy) NSSet<NSString *> *files;
@end

/// Immutable: every change returns a new state, or nil with an error.
@interface SKModsState : NSObject
@property (nonatomic, readonly, copy) NSSet<NSString *> *disabled;
/// The order the player chose, first applied first; mods not named come after.
@property (nonatomic, readonly, copy) NSArray<NSString *> *order;
/// nil = absent: automatic unless the player already chose an order.
@property (nonatomic, readonly, strong, nullable) NSNumber *autoSort;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSArray<NSString *> *> *presets;
@property (nonatomic, readonly) BOOL isAuto;

- (SKModsState *)withEnabled:(NSArray<NSString *> *)files on:(BOOL)on;
- (SKModsState *)forget:(NSString *)file;
- (nullable SKModsState *)moved:(NSArray<NSString *> *)shown file:(NSString *)file to:(NSInteger)to error:(NSError **)error;
- (SKModsState *)withAutoSort:(BOOL)on shown:(NSArray<NSString *> *)shown;
- (nullable SKModsState *)savedPreset:(NSString *)name enabledNow:(NSSet<NSString *> *)enabledNow
                                saved:(NSString *_Nullable *_Nullable)saved error:(NSError **)error;
- (nullable SKModsState *)renamedPreset:(NSString *)from to:(NSString *)to error:(NSError **)error;
- (nullable SKModsState *)deletedPreset:(NSString *)name error:(NSError **)error;
- (NSArray<SKModsPreset *> *)presetListPresent:(NSSet<NSString *> *)present synced:(NSSet<NSString *> *)synced;
- (NSSet<NSString *> *)enabledNow:(NSSet<NSString *> *)present;
- (nullable NSString *)currentPresetPresent:(NSSet<NSString *> *)present synced:(NSSet<NSString *> *)synced;
- (nullable SKModsState *)withPreset:(NSString *)name present:(NSSet<NSString *> *)present
                              synced:(NSSet<NSString *> *)synced error:(NSError **)error;
@end

@interface SKModsStore : NSObject
/// Trimmed, 1 to 60 characters, no control characters, not the pack's own name. nil with an error otherwise.
+ (nullable NSString *)cleanPresetName:(NSString *)name error:(NSError **)error;
/// One path component, not hidden, with a mod extension (any case).
+ (BOOL)isModFileName:(NSString *)name;
+ (BOOL)isModpack:(NSString *)name;
/// The mod files directly in `dir`, by name ignoring case then exactly.
+ (NSArray<NSString *> *)modFileNamesInDirectory:(NSString *)dir;
/// `names` with the ones `order` names first, in that order; the rest follow in their own order.
+ (NSArray<NSString *> *)names:(NSArray<NSString *> *)names inChosenOrder:(NSArray<NSString *> *)order;

/// A missing file reads as defaults; a damaged or oversized one is an error (never "everything on").
+ (nullable SKModsState *)readFromDirectory:(NSString *)dir error:(NSError **)error;
+ (nullable SKModsState *)parseData:(NSData *)data error:(NSError **)error;
+ (NSData *)serialize:(SKModsState *)state;
+ (BOOL)writeState:(SKModsState *)state toDirectory:(NSString *)dir error:(NSError **)error;
/// Reads, changes and writes only when something changed. `change` returns nil with an error to abort.
+ (nullable SKModsState *)updateDirectory:(NSString *)dir
                                   change:(SKModsState *_Nullable (^)(SKModsState *state, NSError **error))change
                                    error:(NSError **)error;

/// The enabled mods in apply order: the saved order when the player chose one, else `optimal` (most files first).
+ (nullable NSArray<NSString *> *)enabledNamesInApplyOrderForDirectory:(NSString *)dir
                                                          filesChanged:(NSInteger (^)(NSString *name))filesChanged
                                                                 error:(NSError **)error;
/// For the fingerprint: "" when automatic, the saved order joined by commas when manual, "?" when unreadable.
+ (NSString *)orderStampForDirectory:(NSString *)dir;
@end

NS_ASSUME_NONNULL_END
