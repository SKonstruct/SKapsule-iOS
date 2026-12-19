#import "SKEditorsPack.h"

#import <CommonCrypto/CommonDigest.h>

static NSString *const kBase = @"https://github.com/SKonstruct/SKradle/releases/download/editors/";
static NSString *const kManifest = @"editors.json";
static NSString *const kErrorDomain = @"SKEditorsPack";

@implementation SKEditorsManifest
@end

static NSError *SKEditorsError(NSString *message) {
    return [NSError errorWithDomain:kErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSString *SKFileSha256(NSString *path) {
    NSInputStream *in = [NSInputStream inputStreamWithFileAtPath:path];
    if (!in) return nil;
    [in open];
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    uint8_t buf[64 * 1024];
    NSInteger n;
    while ((n = [in read:buf maxLength:sizeof buf]) > 0) CC_SHA256_Update(&ctx, buf, (CC_LONG)n);
    BOOL failed = n < 0;
    [in close];
    if (failed) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:64];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

@interface SKEditorsDownload : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, copy) void (^progress)(int);
@property (nonatomic, copy) void (^finished)(NSString *_Nullable file, NSError *_Nullable error);
@end

@implementation SKEditorsDownload
- (void)URLSession:(NSURLSession *)session
                 downloadTask:(NSURLSessionDownloadTask *)task
                 didWriteData:(int64_t)written
            totalBytesWritten:(int64_t)total
    totalBytesExpectedToWrite:(int64_t)expected {
    if (expected > 0) self.progress((int)MIN(100, MAX(0, total * 100 / expected)));
}

- (void)URLSession:(NSURLSession *)session
                 downloadTask:(NSURLSessionDownloadTask *)task
    didFinishDownloadingToURL:(NSURL *)location {
    // The file is deleted when this returns, so it is moved first.
    NSString *kept = [NSTemporaryDirectory() stringByAppendingPathComponent:@"skapsule-editors.download"];
    [NSFileManager.defaultManager removeItemAtPath:kept error:nil];
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)task.response;
    if (http.statusCode != 200) {
        self.finished(nil, SKEditorsError([NSString stringWithFormat:@"HTTP %ld", (long)http.statusCode]));
        return;
    }
    NSError *error = nil;
    [NSFileManager.defaultManager moveItemAtURL:location toURL:[NSURL fileURLWithPath:kept] error:&error];
    self.finished(error ? nil : kept, error);
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error) self.finished(nil, error);
}
@end

@implementation SKEditorsPack

+ (SKEditorsManifest *)parseManifest:(NSData *)data {
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *jar = root[@"mobile_jar"];
    NSDictionary *game = root[@"game"];
    if (![jar isKindOfClass:NSDictionary.class] || ![game isKindOfClass:NSDictionary.class]) return nil;
    NSString *name = jar[@"name"];
    NSString *sha = [jar[@"sha256"] isKindOfClass:NSString.class] ? [jar[@"sha256"] lowercaseString] : nil;
    NSString *code = [game[@"code_sha256"] isKindOfClass:NSString.class] ? [game[@"code_sha256"] lowercaseString] : nil;
    NSNumber *size = jar[@"size"];
    if (![name isKindOfClass:NSString.class] || name.length == 0 || [name containsString:@"/"]) return nil;
    if (sha.length != 64 || code.length == 0 || ![size isKindOfClass:NSNumber.class] || size.longLongValue <= 0) return nil;
    SKEditorsManifest *m = [[SKEditorsManifest alloc] init];
    m.jarName = name;
    m.jarSha256 = sha;
    m.jarSize = size.longLongValue;
    m.gameCodeSha256 = code;
    return m;
}

+ (NSString *)directory {
    const char *home = getenv("SKAPSULE_USER_HOME");
    return [[NSString stringWithUTF8String:home ?: ""] stringByAppendingPathComponent:@".local/share/skapsule-editors"];
}

+ (NSString *)jarPath {
    return [self.directory stringByAppendingPathComponent:@"skradle-editors-mobile.jar"];
}

+ (NSString *)gameJarPath {
    const char *home = getenv("SKAPSULE_HOME");
    return [[NSString stringWithUTF8String:home ?: ""] stringByAppendingPathComponent:@"sk/code/projectx-pcode.jar"];
}

+ (SKEditorsManifest *)installedManifest {
    if (![NSFileManager.defaultManager fileExistsAtPath:self.jarPath]) return nil;
    NSData *data = [NSData dataWithContentsOfFile:[self.directory stringByAppendingPathComponent:kManifest]];
    return [self parseManifest:data];
}

+ (NSString *)gameCodeSha256 {
    return SKFileSha256(self.gameJarPath);
}

+ (void)fetchManifest:(void (^)(SKEditorsManifest *, NSError *))completion {
    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:[kBase stringByAppendingString:kManifest]]
                                         cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                     timeoutInterval:15];
    [[NSURLSession.sharedSession dataTaskWithRequest:req
                                   completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                     NSInteger code = [(NSHTTPURLResponse *)response statusCode];
                                     if (error || code != 200) {
                                         completion(nil, SKEditorsError([NSString
                                                             stringWithFormat:@"Could not reach the editors download (%@).",
                                                                              error ? error.localizedDescription
                                                                                    : [NSString stringWithFormat:@"HTTP %ld", (long)code]]));
                                         return;
                                     }
                                     SKEditorsManifest *m = [self parseManifest:data];
                                     completion(m, m ? nil
                                                     : SKEditorsError(@"The editors download has no jar for this app yet."));
                                   }] resume];
}

+ (void)download:(SKEditorsManifest *)manifest
        progress:(void (^)(int))progress
      completion:(void (^)(NSError *))completion {
    SKEditorsDownload *delegate = [[SKEditorsDownload alloc] init];
    delegate.progress = progress;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration
                                                          delegate:delegate
                                                     delegateQueue:nil];
    delegate.finished = ^(NSString *file, NSError *error) {
      [session finishTasksAndInvalidate];
      if (!file) {
          completion(SKEditorsError([NSString stringWithFormat:@"The editors download failed (%@).", error.localizedDescription]));
          return;
      }
      NSFileManager *fm = NSFileManager.defaultManager;
      NSString *sha = SKFileSha256(file);
      if (![sha isEqualToString:manifest.jarSha256]) {
          [fm removeItemAtPath:file error:nil];
          completion(SKEditorsError(@"The editors download did not match its checksum."));
          return;
      }
      NSString *dir = self.directory;
      [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
      [fm removeItemAtPath:self.jarPath error:nil];
      NSError *moveError = nil;
      if (![fm moveItemAtPath:file toPath:self.jarPath error:&moveError]) {
          completion(SKEditorsError(@"Could not store the editors."));
          return;
      }
      NSDictionary *sidecar = @{
          @"mobile_jar": @{@"name": manifest.jarName, @"sha256": manifest.jarSha256, @"size": @(manifest.jarSize)},
          @"game": @{@"code_sha256": manifest.gameCodeSha256}
      };
      [[NSJSONSerialization dataWithJSONObject:sidecar options:0 error:nil]
          writeToFile:[dir stringByAppendingPathComponent:kManifest] atomically:YES];
      completion(nil);
    };
    [[session downloadTaskWithURL:[NSURL URLWithString:[kBase stringByAppendingString:manifest.jarName]]] resume];
}

@end
