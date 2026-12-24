#import <UIKit/UIKit.h>

extern const CGSize SKBrandLogoBox;
extern const NSInteger SKBrandLogoPieces;
extern const char *const SKBrandLogoPaths[8];
/// playDock: how long the flight should take, and all of it with the flash.
extern const CFTimeInterval SKBrandLogoDockFly, SKBrandLogoDock;

/// The brand glyph (four pieces) drawn as layers: assembles in, loops as a wave while something loads, and stops.
/// Same motion rules on both apps: 80 ms stagger, expo-out, 94% to 100%, one flash, no bounce or glow.
@interface SKBrandLogoView : UIView
/// Width 90 pt; the height follows the glyph's aspect.
+ (CGSize)defaultSize;
/// Pieces drop in one after another, flash once, then the completion runs.
- (void)playIntroWithCompletion:(void (^)(void))completion;
- (void)startLoop;
/// While the host flies the glyph home: the pieces come apart, then fall onto each other from the bottom up and lock
/// with one flash.
- (void)playDock;
/// Ends every animation and shows the whole glyph.
- (void)stop;
/// UIActivityIndicatorView's names, so the boot screen can keep calling them: intro, then loop.
- (void)startAnimating;
- (void)stopAnimating;
@end
