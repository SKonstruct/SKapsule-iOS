#pragma once

#import <Foundation/Foundation.h>

/// Left in sk/ while mod apply/remove rebuilds rsrc/; still there on the next launch means it was interrupted.
static NSString *const SKRsrcRebuildingMarker = @".rsrc_rebuilding";

@interface SKInstaller : NSObject
+ (BOOL)isInstalled;
+ (BOOL)installWithProgress:(void (^)(NSString *status))progress;
/// Whether the last failed install only lacked a connection: the user's network, not a defect.
+ (BOOL)failedOffline;

/// Copies any bundled jar that differs from its staged copy. Cheap; call every launch
/// so an app update replaces jars even when the version marker has not moved.
+ (void)refreshStagedJars;

/// Deletes any getdown-managed jar that no longer yields its resources, so the next
/// getdown pass refetches it. Cheap; call before starting the JVM.
+ (void)repairGameJars;

/// Clears the getdown markers for the rsrc bundles when their unpacked tree is missing,
/// so the next getdown pass re-extracts them without re-downloading.
+ (void)repairUnpackedResources;

/// Removes a resource plus its getdown ".jarv" marker, forcing a refetch.
+ (void)dropGetdownResource:(NSString *)path;
+ (NSString *)credFilePath;
/// Removes the saved Steam token together with the key that seals it.
+ (void)clearSteamLogin;
@end
