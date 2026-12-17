#import "SKModsImport.h"
#import "SKModsScan.h"
#import "SKModsState.h"
#import <stdio.h>
#import <sys/stat.h>
#import <unistd.h>

const unsigned long long SKModsMaxFileBytes = 1024ULL * 1024 * 1024;

@implementation SKModsImportResult {
@public
    NSString *_addedAs;
    BOOL _renamed, _refused;
    SKModsWhy _why;
}
@synthesize addedAs = _addedAs, renamed = _renamed, refused = _refused, why = _why;
+ (instancetype)refusal:(SKModsWhy)why {
    SKModsImportResult *r = [[SKModsImportResult alloc] init];
    r->_refused = YES;
    r->_why = why;
    return r;
}
@end

@implementation SKModsImport

+ (BOOL)refusesName:(NSString *)name size:(long long)size why:(SKModsWhy *)why {
    NSString *l = name.lowercaseString;
    if (!([l hasSuffix:@".zip"] || [l hasSuffix:@".jar"] || [l hasSuffix:@".modpack"])) *why = SKModsWhyNotAModFile;
    else if ([name hasPrefix:@"."]) *why = SKModsWhyHiddenName;
    else if (![SKModsStore isModFileName:name]) *why = SKModsWhyBadName;
    else if (size > 0 && (unsigned long long)size > SKModsMaxFileBytes) *why = SKModsWhyTooLarge;
    else return NO;
    return YES;
}

+ (NSNumber *)contentsRefusalForFile:(NSString *)path gameVersion:(NSString *)gameVersion protectedFiles:(NSSet<NSString *> *)prot {
    SKModsScanned *m = [SKModsScan scanFile:path gameVersion:gameVersion protectedFiles:prot problem:nil];
    if (!m) return @(SKModsWhyNotUsable);
    if (m.parts.count == 0) return @(SKModsWhyEmptyModpack);
    if (!m.holdsChanges) return @(SKModsWhyNoFiles);
    return nil;
}

+ (NSString *)numbered:(NSString *)name n:(NSInteger)n {
    if (n <= 1) return name;
    NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location != NSNotFound && dot.location > 0) {
        return [NSString stringWithFormat:@"%@ (%ld)%@", [name substringToIndex:dot.location], (long)n, [name substringFromIndex:dot.location]];
    }
    return [NSString stringWithFormat:@"%@ (%ld)", name, (long)n];
}

+ (SKModsImportResult *)addToDirectory:(NSString *)modsDir name:(NSString *)name size:(long long)size
                           gameVersion:(NSString *)gameVersion protectedFiles:(NSSet<NSString *> *)prot
                                  open:(NSInputStream *(^)(void))open {
    SKModsWhy why;
    if ([self refusesName:name size:size why:&why]) return [SKModsImportResult refusal:why];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:modsDir withIntermediateDirectories:YES attributes:nil error:nil]) {
        return [SKModsImportResult refusal:SKModsWhyCopyFailed];
    }
    NSString *tmp = [modsDir stringByAppendingPathComponent:[NSString stringWithFormat:@".adding-%@-%@", NSUUID.UUID.UUIDString, name]];
    @try {
        NSInputStream *in = open();
        if (!in) return [SKModsImportResult refusal:SKModsWhyUnreadable];
        [in open];
        FILE *out = fopen(tmp.fileSystemRepresentation, "wb");
        if (!out) {
            [in close];
            return [SKModsImportResult refusal:SKModsWhyCopyFailed];
        }
        uint8_t buf[64 * 1024];
        unsigned long long copied = 0;
        SKModsWhy failure = SKModsWhyCopyFailed;
        BOOL ok = YES;
        while (YES) {
            NSInteger n = [in read:buf maxLength:sizeof buf];
            if (n < 0) { ok = NO; failure = SKModsWhyUnreadable; break; }
            if (n == 0) break;
            copied += n;
            if (copied > SKModsMaxFileBytes) { ok = NO; failure = SKModsWhyTooLarge; break; }
            if (fwrite(buf, 1, n, out) != (size_t)n) { ok = NO; break; }
        }
        if (ok && (fflush(out) != 0)) ok = NO;
        fclose(out);
        [in close];
        if (!ok) return [SKModsImportResult refusal:failure];
        NSNumber *bad = [self contentsRefusalForFile:tmp gameVersion:gameVersion protectedFiles:prot];
        if (bad) return [SKModsImportResult refusal:(SKModsWhy)bad.integerValue];
        for (NSInteger n = 1; n <= 999; n++) {
            NSString *candidate = [self numbered:name n:n];
            NSString *dest = [modsDir stringByAppendingPathComponent:candidate];
            struct stat st;
            if (lstat(dest.fileSystemRepresentation, &st) == 0) continue;
            // Neither call replaces: a hard link and a plain link both fail when the name was taken meanwhile.
            if (link(tmp.fileSystemRepresentation, dest.fileSystemRepresentation) != 0) {
                if (errno == EEXIST) continue;
                if (renamex_np(tmp.fileSystemRepresentation, dest.fileSystemRepresentation, RENAME_EXCL) != 0) {
                    if (errno == EEXIST) continue;
                    return [SKModsImportResult refusal:SKModsWhyCopyFailed];
                }
            }
            SKModsImportResult *r = [[SKModsImportResult alloc] init];
            r->_addedAs = candidate;
            r->_renamed = n > 1;
            return r;
        }
        return [SKModsImportResult refusal:SKModsWhyTooManySameName];
    } @finally {
        [fm removeItemAtPath:tmp error:nil];
    }
}

@end
