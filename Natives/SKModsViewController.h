#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The mod manager: every mod in the mods folder with its switch, filters, bulk actions, presets, order, adding through
/// the Files picker, and SirDank's Modpack. It only edits the folder and `.skapsule-mods.json` (SKModsState); the
/// launcher applies the mods by itself when it comes back to the front. Same rules as Android's ModsActivity.
@interface SKModsViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
