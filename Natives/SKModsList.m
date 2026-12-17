#import "SKModsList.h"
#import "SKModsScan.h"

@implementation SKModsItem
+ (instancetype)itemWithFile:(NSString *)file enabled:(BOOL)enabled warning:(BOOL)warning tags:(NSSet<NSString *> *)tags
                      search:(NSString *)search {
    SKModsItem *i = [[SKModsItem alloc] init];
    i->_file = [file copy];
    i->_enabled = enabled;
    i->_warning = warning;
    i->_tags = [tags copy];
    i->_search = [search copy];
    return i;
}
@end

@implementation SKModsList

+ (NSString *)searchTextWithTitle:(NSString *)title file:(NSString *)file author:(NSString *)author
                      description:(NSString *)description tags:(NSArray<NSString *> *)tags {
    return [[NSString stringWithFormat:@"%@ %@ %@ %@ %@", title, file, author, description, [tags componentsJoinedByString:@" "]] lowercaseString];
}

static NSString *SKNeedle(NSString *query) {
    return [[query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
}

+ (SKModsStatus)effectiveStatus:(NSArray<SKModsItem *> *)items status:(SKModsStatus)status {
    if (status != SKModsStatusWarnings) return status;
    for (SKModsItem *i in items) if (i.warning) return status;
    return SKModsStatusAll;
}

+ (NSString *)effectiveTag:(NSArray<SKModsItem *> *)items tag:(NSString *)tag {
    if (tag.length == 0) return tag;
    for (SKModsItem *i in items) if ([i.tags containsObject:tag]) return tag;
    return @"";
}

+ (NSArray<SKModsItem *> *)shown:(NSArray<SKModsItem *> *)items status:(SKModsStatus)status tag:(NSString *)tag query:(NSString *)query {
    NSString *n = SKNeedle(query);
    NSMutableArray *out = [NSMutableArray array];
    for (SKModsItem *i in items) {
        BOOL s = status == SKModsStatusAll || (status == SKModsStatusEnabled && i.enabled) ||
                 (status == SKModsStatusDisabled && !i.enabled) || (status == SKModsStatusWarnings && i.warning);
        if (s && (tag.length == 0 || [i.tags containsObject:tag]) && (n.length == 0 || [i.search containsString:n])) [out addObject:i];
    }
    return out;
}

+ (BOOL)isFilteringStatus:(SKModsStatus)status tag:(NSString *)tag query:(NSString *)query {
    return status != SKModsStatusAll || tag.length > 0 || SKNeedle(query).length > 0;
}

+ (NSArray<NSString *> *)tagsPresent:(NSArray<SKModsItem *> *)items {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *t in SKModsScan.allTagIds) {
        for (SKModsItem *i in items) {
            if ([i.tags containsObject:t]) {
                [out addObject:t];
                break;
            }
        }
    }
    return out;
}

@end
