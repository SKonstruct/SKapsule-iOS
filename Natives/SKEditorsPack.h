#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What editors.json says about the jar this app uses: the one without the desktop LWJGL classes and natives
/// (`mobile_jar`, which SKapsule uses too), and the game version it was built for.
@interface SKEditorsManifest : NSObject
@property (nonatomic, copy) NSString *jarName;
@property (nonatomic, copy) NSString *jarSha256;
@property (nonatomic, assign) long long jarSize;
@property (nonatomic, copy) NSString *gameCodeSha256;
@end

/// SKradle's editors pack (Silverweave), downloaded from its rolling `editors` release. Same rules as Android's EditorsPack.kt.
@interface SKEditorsPack : NSObject

/// Nil unless the manifest names an `mobile_jar` with a plain file name, a 64-digit SHA-256 and a size.
+ (nullable SKEditorsManifest *)parseManifest:(NSData *)data;

+ (NSString *)directory;
+ (NSString *)jarPath;
/// The stored pack's manifest, nil when there is no usable pack.
+ (nullable SKEditorsManifest *)installedManifest;
/// SHA-256 of the installed game's code jar, nil when the game is not installed.
+ (nullable NSString *)gameCodeSha256;
+ (NSString *)gameJarPath;

+ (void)fetchManifest:(void (^)(SKEditorsManifest *_Nullable manifest, NSError *_Nullable error))completion;
/// Downloads the jar, keeps it only when its SHA-256 matches, then records the manifest. @c progress is 0 to 100; the
/// callbacks come on a background queue.
+ (void)download:(SKEditorsManifest *)manifest
        progress:(void (^)(int percent))progress
      completion:(void (^)(NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
