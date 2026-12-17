#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The Mods page's three filters, as SKradle's `ModsPage.qml` and Android's `ModsList.kt`: one status, one type and the
/// search text, and a mod must pass all three. The number on each status or type counts what it would list given the
/// other two, so a number always matches the list. Foundation only.
typedef NS_ENUM(NSInteger, SKModsStatus) {
    SKModsStatusAll,
    SKModsStatusEnabled,
    SKModsStatusDisabled,
    SKModsStatusWarnings,
};

@interface SKModsItem : NSObject
@property (nonatomic, readonly, copy) NSString *file;
@property (nonatomic, readonly) BOOL enabled, warning;
@property (nonatomic, readonly, copy) NSSet<NSString *> *tags;
@property (nonatomic, readonly, copy) NSString *search;
+ (instancetype)itemWithFile:(NSString *)file enabled:(BOOL)enabled warning:(BOOL)warning tags:(NSSet<NSString *> *)tags
                      search:(NSString *)search;
@end

@interface SKModsList : NSObject
/// Lower case, the one string the search box looks in.
+ (NSString *)searchTextWithTitle:(NSString *)title file:(NSString *)file author:(NSString *)author
                      description:(NSString *)description tags:(NSArray<NSString *> *)tags;
+ (SKModsStatus)effectiveStatus:(NSArray<SKModsItem *> *)items status:(SKModsStatus)status;
+ (NSString *)effectiveTag:(NSArray<SKModsItem *> *)items tag:(NSString *)tag;
+ (NSArray<SKModsItem *> *)shown:(NSArray<SKModsItem *> *)items status:(SKModsStatus)status tag:(NSString *)tag query:(NSString *)query;
+ (BOOL)isFilteringStatus:(SKModsStatus)status tag:(NSString *)tag query:(NSString *)query;
/// The type ids that exist among the mods, in a fixed order.
+ (NSArray<NSString *> *)tagsPresent:(NSArray<SKModsItem *> *)items;
@end

NS_ASSUME_NONNULL_END
