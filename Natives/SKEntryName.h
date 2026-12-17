#import <Foundation/Foundation.h>

/// The path an archive entry lands on, lowercase: "./config/x", "config//x" and "a/../config/x" all name config/x.
/// Header-only so SKModOrder and SKZipUtils share it without linking each other. Same rule as Android's
/// `ModsOrder.normalized`.
static inline NSString *SKNormalizedEntryName(NSString *entryName) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in [[entryName stringByReplacingOccurrencesOfString:@"\\"
                                                                 withString:@"/"] componentsSeparatedByString:@"/"]) {
        if (part.length == 0 || [part isEqualToString:@"."]) continue;
        if ([part isEqualToString:@".."]) {
            if (parts.count) [parts removeLastObject];
        } else {
            [parts addObject:part];
        }
    }
    return [parts componentsJoinedByString:@"/"].lowercaseString;
}
