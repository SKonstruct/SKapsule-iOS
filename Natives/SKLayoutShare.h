#import <Foundation/Foundation.h>

/// Export/import format and preset store; Foundation only, so it builds in a plain macOS test. Port of Android's
/// TouchLayoutShare.kt and TouchLayoutPresets.kt: a file must be accepted or refused identically on both, so change
/// both and keep Natives/Tests/fixtures in step.
///
///   { "format": "skapsule-controls", "version": 1, "name": "My layout",
///     "globalOpacity": 0.4, "actionBarVisible": false,
///     "nodes": [ { "id": "btn_esc", "xPercent": 0.06, "yPercent": 0.1, "scale": 1.0, "visible": true } ] }
///
/// Shared: position, size, visibility and stick options of known nodes, global opacity and "Show Combat Buttons"; never `renderScale`,
/// `controlsEnabled` or what a control sends (always from the app's own nodes; the one exception: `aimOnly` stops the right stick attacking). A file is untrusted: format and version
/// checked, size and node count capped, numbers finite and clamped, duplicate ids refused, unknown ids ignored; any
/// structural problem refuses it.

extern NSString *const SKLayoutShareErrorDomain;

typedef NS_ENUM(NSInteger, SKLayoutShareError) {
    SKLayoutShareErrorInvalid = 1,
    SKLayoutShareErrorNewer,
    SKLayoutShareErrorTooLarge,
};

extern const NSUInteger SKLayoutShareMaxBytes;
extern const NSUInteger SKLayoutShareMaxNodes;
extern const NSUInteger SKLayoutShareMaxNameLength;
extern const NSUInteger SKLayoutShareMaxPresets;
/// Reserved: a user preset can't take this name, so the list never shows two.
extern NSString *const SKLayoutBuiltInName;

@interface SKSharedNode : NSObject
@property (nonatomic, copy) NSString *nodeId;
@property (nonatomic, assign) double xPercent;
@property (nonatomic, assign) double yPercent;
@property (nonatomic, assign) double scale;
@property (nonatomic, assign) BOOL visible;
@property (nonatomic, assign) BOOL autoRotate;
@property (nonatomic, strong) NSNumber *fixedBase;  // nil when the file doesn't say
@property (nonatomic, assign) BOOL aimOnly;
@end

@interface SKSharedLayout : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) double globalOpacity;
@property (nonatomic, assign) BOOL actionBarVisible;
@property (nonatomic, copy) NSArray<SKSharedNode *> *nodes;

+ (NSString *)cleanName:(NSString *)raw;

/// Nil and *error (SKLayoutShareErrorDomain) when refused; `knownIds` is the node ids this build has.
+ (instancetype)parseData:(NSData *)data knownIds:(NSSet<NSString *> *)knownIds error:(NSError **)error;

- (NSData *)jsonData;
- (SKSharedNode *)nodeForId:(NSString *)nodeId;
@end

/// Entries are stored in the export format and re-validated on every read: a corrupt one is skipped, never applied.
@interface SKLayoutPresets : NSObject
@property (nonatomic, copy) NSString *active;  // last applied/saved; a marker, not a promise
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults knownIds:(NSSet<NSString *> *)knownIds;
- (NSArray<SKSharedLayout *> *)all;
- (SKSharedLayout *)presetNamed:(NSString *)name;
/// Saves as a new preset and returns the name it got ("name (2)" when taken or reserved); never
/// overwrites. Nil when the list is full.
- (NSString *)addLayout:(SKSharedLayout *)layout;
- (void)deleteNamed:(NSString *)name;
@end
