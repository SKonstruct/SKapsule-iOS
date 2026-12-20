#import "SKNewsFeed.h"

/**
 * From KnightLauncher's "Flamingo" service (the desktop launcher's feed, so both show the same thing). The service is
 * plain HTTP on port 6060, so everything it returns is hostile: image and link are dropped unless HTTPS, and the image
 * download is size-capped.
 */

// The service answers 500 unless the User-Agent is KnightLauncher's and the id is a name-based (v3) UUID. Like
// KnightLauncher's, the id is made once per install; it is random, not derived from the device or the player.
static NSString *const kUserAgent = @"Mozilla/5.0 (Windows NT 6.1; WOW64) AppleWebKit/537.11 (KHTML, like Gecko) Chrome/23.0.1271.95 Safari/537.11";
static NSString *const kFeedURLBase = @"http://flamingo.knightlauncher.com:6060/server-list/?machineId=";
static NSString *const kStatusURL = @"http://flamingo.knightlauncher.com:6060/status/";
static NSString *const kMachineIDKey = @"machine_id";

static NSString *sk_machine_id(NSUserDefaults *defaults) {
    NSString *saved = [defaults stringForKey:kMachineIDKey];
    NSUUID *parsed = saved ? [[NSUUID alloc] initWithUUIDString:saved] : nil;
    uuid_t bytes;
    if (parsed) {
        [parsed getUUIDBytes:bytes];
        if ((bytes[6] >> 4) == 3) return saved.lowercaseString;
    }
    arc4random_buf(bytes, sizeof bytes);
    bytes[6] = (bytes[6] & 0x0f) | 0x30;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    NSString *id = [[NSUUID alloc] initWithUUIDBytes:bytes].UUIDString.lowercaseString;
    [defaults setObject:id forKey:kMachineIDKey];
    return id;
}

static NSString *const kCacheKey = @"news_cache_json";
static NSString *const kCacheTimeKey = @"news_cache_time";
static const NSTimeInterval kCacheTTL = 6 * 60 * 60;
static const NSUInteger kMaxFeedBytes = 256 * 1024;
static const NSTimeInterval kImageMaxAge = 30 * 24 * 60 * 60;
static const NSUInteger kMaxImageBytes = 1024 * 1024;
// A small file can declare a huge canvas; the pixel count is what decoding costs.
static const CGFloat kMaxImageSide = 4096;
static const CGFloat kMaxImagePixels = 8 * 1024 * 1024;

@implementation SKNewsItem
- (BOOL)isEndingSoon {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    return self.endsAt > 0 && self.startsAt <= now && now < self.endsAt && self.endsAt - now < 2 * 24 * 60 * 60;
}
@end

#pragma mark - Parsing

/// A field as a string: numbers become their decimal form (as Android's optString and
/// KnightLauncher's getLong both accept either), anything else @"".
static NSString *sk_str(NSDictionary *d, NSString *key) {
    id v = d[key];
    if ([v isKindOfClass:NSString.class]) return v;
    return [v isKindOfClass:NSNumber.class] ? [v stringValue] : @"";
}

/**
 * Nil without a title. Image and link are kept only when HTTPS (such an event still shows, as upstream, without a
 * banner or tap target). `banner` is `url|intensity` (we use our own scrim), `content` is `title|body`; timestamps are
 * millisecond strings.
 */
static SKNewsItem *sk_event(NSString *banner, NSString *content, NSString *link, NSString *startsAt, NSString *endsAt) {
    NSRange split = [content rangeOfString:@"|"];
    NSString *title = split.location == NSNotFound ? content : [content substringToIndex:split.location];
    title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (title.length == 0 || [title caseInsensitiveCompare:@"null"] == NSOrderedSame) return nil;

    SKNewsItem *item = [SKNewsItem new];
    item.title = title;
    item.body = split.location == NSNotFound
                    ? @""
                    : [[content substringFromIndex:NSMaxRange(split)] stringByReplacingOccurrencesOfString:@"\\n"
                                                                                                withString:@"\n"];
    NSString *imageURL = [banner componentsSeparatedByString:@"|"].firstObject;
    item.imageURL = [imageURL hasPrefix:@"https://"] ? imageURL : nil;
    item.link = [link hasPrefix:@"https://"] ? link : nil;
    item.startsAt = startsAt.doubleValue / 1000.0;
    item.endsAt = endsAt.doubleValue / 1000.0;
    return item;
}

/**
 * Mirrors KnightLauncher 2.8's updateBanner: Official's `events` minus ended ones (upcoming stay), `defaultEvent*` only
 * when nothing else is left; the legacy `announce*` fields are ignored, as upstream does.
 */
static NSArray<SKNewsItem *> *sk_parse(NSData *data) {
    // Flamingo writes a trailing comma after the last field of every `events` entry.
    // JSON5 parsing accepts that by definition; plain parsing only happens to on newer OSes.
    NSJSONReadingOptions options = NSJSONReadingJSON5Allowed;
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:options error:nil];
    if (![json isKindOfClass:NSDictionary.class]) return @[];
    NSArray *servers = json[@"serverlist"];
    if (![servers isKindOfClass:NSArray.class]) return @[];

    NSDictionary *server = nil;
    for (NSDictionary *candidate in servers) {
        if (![candidate isKindOfClass:NSDictionary.class]) continue;
        if (!server) server = candidate;
        if ([sk_str(candidate, @"name") isEqualToString:@"Official"]) {
            server = candidate;
            break;
        }
    }
    if (!server) return @[];

    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSMutableArray<SKNewsItem *> *items = [NSMutableArray array];
    NSArray *events = [server[@"events"] isKindOfClass:NSArray.class] ? server[@"events"] : @[];
    for (NSDictionary *e in events) {
        if (![e isKindOfClass:NSDictionary.class]) continue;
        SKNewsItem *item = sk_event(sk_str(e, @"banner"), sk_str(e, @"content"), sk_str(e, @"link"),
                                    sk_str(e, @"startsAt"), sk_str(e, @"endsAt"));
        if (item && (item.endsAt == 0 || item.endsAt > now)) [items addObject:item];
    }
    if (items.count > 0) return items;

    SKNewsItem *fallback = sk_event(sk_str(server, @"defaultEventBanner"), sk_str(server, @"defaultEventContent"),
                                    sk_str(server, @"defaultEventLink"), sk_str(server, @"defaultEventStartsAt"),
                                    sk_str(server, @"defaultEventEndsAt"));
    return fallback ? @[fallback] : @[];
}

#pragma mark - Capped download

/// Collects a response body, cancelling the transfer as soon as it passes `limit`, rather than
/// buffering whatever an unauthenticated host sends.
@interface SKCappedFetch : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, assign) NSUInteger limit;
@property (nonatomic, strong) NSMutableData *body;
@property (nonatomic, assign) NSInteger status;
@property (nonatomic, assign) BOOL overflow;
@property (nonatomic, copy) void (^done)(NSData *data);
@end

@implementation SKCappedFetch
- (void)URLSession:(NSURLSession *)session
              dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response
     completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    self.status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    if (self.status != 200 || response.expectedContentLength > (long long)self.limit) {
        self.overflow = self.status == 200;
        handler(NSURLSessionResponseCancel);
        return;
    }
    handler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    [self.body appendData:data];
    if (self.body.length > self.limit) {
        self.overflow = YES;
        [task cancel];
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    BOOL ok = !error && !self.overflow && self.status == 200 && self.body.length > 0;
    if (!ok) NSLog(@"[SKNewsFeed] request failed: HTTP %ld, %lu bytes, %@", (long)self.status, (unsigned long)self.body.length, error.localizedDescription ?: @"no error");
    self.done(ok ? self.body : nil);
}
@end

/// Calls `done` off the main queue with the body, or nil on any error, non-200, or oversize.
static void sk_fetch_capped(NSURLRequest *request, NSUInteger limit, void (^done)(NSData *data)) {
    SKCappedFetch *fetch = [SKCappedFetch new];
    fetch.limit = limit;
    fetch.body = [NSMutableData data];
    fetch.done = done;
    NSURLSession *session =
        [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration
                                      delegate:fetch
                                 delegateQueue:nil];
    [[session dataTaskWithRequest:request] resume];
    [session finishTasksAndInvalidate];  // releases the delegate once the task is done
}

#pragma mark - Public API

void SKNewsFetch(void (^completion)(NSArray<SKNewsItem *> *)) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSData *cached = [defaults dataForKey:kCacheKey];
    NSDate *cachedAt = [defaults objectForKey:kCacheTimeKey];

    if (cached && cachedAt && -cachedAt.timeIntervalSinceNow < kCacheTTL) {
        NSArray<SKNewsItem *> *items = sk_parse(cached);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(items); });
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kFeedURLBase stringByAppendingString:sk_machine_id(defaults)]]];
    [request setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];
    request.timeoutInterval = 10;

    // The service answers the feed with `500` until the caller's address has asked for its status, as KnightLauncher
    // does at start.
    NSMutableURLRequest *greeting = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kStatusURL]];
    [greeting setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];
    greeting.timeoutInterval = 10;
    sk_fetch_capped(greeting, 4096, ^(NSData *ignored) {
        sk_fetch_capped(request, kMaxFeedBytes, ^(NSData *data) {
          // Parse first: a captive portal's 200 must not replace a good cache.
          NSArray<SKNewsItem *> *items = data ? sk_parse(data) : @[];
          if (data && items.count == 0) {
              // The service answers 200 with `500` when it refuses a request.
              NSString *start = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN(data.length, 40))] encoding:NSUTF8StringEncoding];
              NSLog(@"[SKNewsFeed] no events in answer: %lu bytes, starts \"%@\"", (unsigned long)data.length, [[start componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@""]);
          }
          if (items.count > 0) {
              [defaults setObject:data forKey:kCacheKey];
              [defaults setObject:NSDate.date forKey:kCacheTimeKey];
          } else if (cached) {
              // A stale cache still beats an empty home screen.
              items = sk_parse(cached);
          }
          dispatch_async(dispatch_get_main_queue(), ^{ completion(items); });
        });
    });
}

void SKNewsFetchImage(NSString *urlString, void (^completion)(UIImage *)) {
    if (![urlString hasPrefix:@"https://"]) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return;
    }

    NSString *cacheDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [cacheDir
        stringByAppendingPathComponent:[NSString stringWithFormat:@"news-%lx.img", (unsigned long)urlString.hash]];

    NSData *onDisk = [NSData dataWithContentsOfFile:path];
    // A picture can change behind the same address: look again after a month, and keep the old one if that fails.
    NSDate *modified = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
    BOOL stale = modified && -modified.timeIntervalSinceNow > kImageMaxAge;
    if (onDisk.length > 0 && !stale) {
        UIImage *image = [UIImage imageWithData:onDisk];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    [request setValue:@"SKapsule-iOS" forHTTPHeaderField:@"User-Agent"];
    request.timeoutInterval = 15;

    sk_fetch_capped(request, kMaxImageBytes, ^(NSData *data) {
      UIImage *image = data ? [UIImage imageWithData:data] : nil;
      CGFloat w = image.size.width * image.scale, h = image.size.height * image.scale;
      if (image && (w > kMaxImageSide || h > kMaxImageSide || w * h > kMaxImagePixels)) image = nil;
      if (image) [data writeToFile:path atomically:YES];
      if (!image && onDisk.length > 0) image = [UIImage imageWithData:onDisk];
      dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
    });
}

/// "2d" / "5h" / "soon" for a span, for the chip to prefix.
static NSString *sk_span(NSTimeInterval remaining) {
    int hours = (int)(remaining / 3600);
    if (hours >= 48) return [NSString stringWithFormat:@"%dd", hours / 24];
    if (hours >= 1) return [NSString stringWithFormat:@"%dh", hours];
    return @"soon";
}

NSString *SKNewsStatusLabel(NSTimeInterval startsAt, NSTimeInterval endsAt) {
    if (startsAt <= 0 && endsAt <= 0) return nil;  // evergreen: nothing to count down
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (startsAt > now) return [NSString stringWithFormat:@"Starts in %@", sk_span(startsAt - now)];
    if (endsAt > 0 && endsAt <= now) return @"Ended";
    if (endsAt > 0) return [NSString stringWithFormat:@"Ends in %@", sk_span(endsAt - now)];
    return nil;
}
