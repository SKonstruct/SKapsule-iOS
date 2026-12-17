#ifndef SKWEBTOOLSVIEWCONTROLLER_H
#define SKWEBTOOLSVIEWCONTROLLER_H

#import <UIKit/UIKit.h>

/// Spiral Knights websites (Auction House, Kozmas, gate map viewer) inside the launcher. Uses the default
/// WKWebsiteDataStore, which keeps cookies and local storage on disk, so a sign-in survives restarts.
@interface SKWebToolsViewController : UIViewController
@end

#endif /* SKWEBTOOLSVIEWCONTROLLER_H */
