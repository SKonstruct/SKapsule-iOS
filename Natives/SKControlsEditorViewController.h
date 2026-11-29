#ifndef SKCONTROLSEDITORVIEWCONTROLLER_H
#define SKCONTROLSEDITORVIEWCONTROLLER_H

#import <UIKit/UIKit.h>

/// The touch-control editor, hosted without a game behind it.
@interface SKControlsEditorViewController : UIViewController
/// Open on the Settings page instead of the Edit page (the launcher's Graphics Settings).
@property (nonatomic, assign) BOOL opensSettingsPage;
@end

#endif /* SKCONTROLSEDITORVIEWCONTROLLER_H */
