#pragma once

#import <Foundation/Foundation.h>
#import "SKModPack.h"
#import "SKModSync.h"

NS_ASSUME_NONNULL_BEGIN

@interface SKModSyncReport : NSObject
@property (nonatomic) NSInteger downloaded, skipped, deleted;
@property (nonatomic, copy) NSArray<NSString *> *failed;
@property (nonatomic) BOOL cancelled;
@end

@interface SKModManager : NSObject

+ (instancetype)sharedManager;

/// What the last check or download found since the app started; nil until then. The launcher asks
/// GitHub once per start and shows Download, Update or "up to date" from this.
@property (nonatomic, strong, nullable) SKModPackStatus *modpackStatus;
@property (nonatomic) BOOL modpackCheckLimited;

/**
 Reads the modpack listing and compares it with the mods folder without changing anything: a file whose
 size differs from the listing's is out of date without being read, only the others are hashed.
 Calls completion on the main queue with the status, or nil when it could not be found out (offline,
 rate-limited): that is not an error, the button just keeps its default.
 */
- (void)checkModpackStatusWithCompletion:(void (^)(SKModPackStatus *_Nullable status))completion;

/**
 Downloads the modpack, checking each file's blob SHA-1 and writing only files from the trusted raw.githubusercontent.com
 host. `progress` gets the file number and the total on the main queue; `cancel` is asked before each file (the one
 running finishes; nothing is deleted and earlier claims stay). A file that fails does not stop the rest; it is in
 `report.failed`. Only files an earlier sync wrote are ever deleted. `completion` runs on the main queue.
 */
- (void)syncModpackWithProgress:(void (^)(NSInteger current, NSInteger total))progress
                         cancel:(BOOL (^)(void))cancel
                     completion:(void (^)(SKModSyncReport *_Nullable report, NSError *_Nullable error))completion;

/// What the Mods page needs besides the sync: the game's protected files, the files the last sync wrote, the game version
/// from getdown.txt and the mods folder.
+ (NSSet<NSString *> *)protectedFiles;
+ (NSSet<NSString *> *)syncedFileNames;
+ (NSSet<NSString *> *)packFileNames;
+ (nullable NSString *)gameVersion;
+ (NSString *)modsDirectory;

/**
 Extracts resources, merges class overrides into config.jar, and patches locale files in projectx-config.jar.
 Calls progress block with float values from 0.0 to 1.0.
 */
- (void)applyModsWithProgress:(void (^)(float progress, NSString *status))progressBlock
                   completion:(void (^)(BOOL success, NSString *_Nullable summary,
                                        NSArray<NSString *> *_Nullable warnings,
                                        NSError *_Nullable error))completionBlock;

/// What the launcher should do by itself now (SKModSync.h): apply after the mods folder changed, restore after every
/// mod was removed, else nothing. Cheap, reads only file attributes; main thread.
- (SKModSyncAction)pendingSyncAction;
/// The fingerprint that decision rests on. The launcher remembers a failed one, so it reports once, not on every
/// return.
- (NSString *)syncKey;

/**
 Restores the original game files by removing all applied mod overrides ("Reset Game Files").
 */
- (void)removeModsWithProgress:(void (^)(float progress, NSString *status))progressBlock
                    completion:
                        (void (^)(BOOL success, NSString *_Nullable summary, NSError *_Nullable error))completionBlock;

/**
 Keeps a verified copy of a code jar ("config.jar") before something other than the game edits it,
 so a later restore needs no network. Does nothing if the jar isn't the game's own. Call off the main queue.
 */
+ (void)preservePristineCodeJarNamed:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
