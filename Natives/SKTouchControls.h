#import <UIKit/UIKit.h>
#import "SKLayoutShare.h"

typedef NS_ENUM(NSInteger, SKControlType) {
    SKControlTypeButton,
    SKControlTypeJoystickLeft,
    SKControlTypeJoystickRight,
};

/// A single on-screen control. Positions are fractions of the overlay's size and refer to
/// the control's centre, so a layout survives rotation and different devices. Mirrors
/// ControlNode in the Android port (touch/TouchControlModels.kt).
@interface SKControlNode : NSObject
@property (nonatomic, copy) NSString *nodeId;
@property (nonatomic, assign) SKControlType type;
@property (nonatomic, assign) CGFloat xPercent;
@property (nonatomic, assign) CGFloat yPercent;
@property (nonatomic, assign) CGFloat scale;
@property (nonatomic, assign) BOOL visible;
@property (nonatomic, assign) NSInteger buttonCode;
@property (nonatomic, assign) NSInteger keyCode;
@property (nonatomic, assign) BOOL isAxisTrigger;
@property (nonatomic, assign) BOOL isToggle;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, assign) BOOL isActionBar;
/// Left stick only; stored inverted so a layout saved before the option (a missing key decodes as NO) keeps auto-rotate
/// on.
@property (nonatomic, assign) BOOL holdFacing;
@property (nonatomic, assign) BOOL autoRotate;
/// Sticks only; nil (saved before the option) means the stick's default: the right one is fixed, the left floats.
@property (nonatomic, strong) NSNumber *fixedBase;
@property (nonatomic, assign, readonly) BOOL isFixed;
/// Right stick only: it turns the player and never attacks.
@property (nonatomic, assign) BOOL aimOnly;
/// Stored inverted, as holdFacing, so a layout saved before the option vibrates.
@property (nonatomic, assign) BOOL hapticsOff;
@end

@interface SKTouchLayout : NSObject
@property (nonatomic, assign) CGFloat globalOpacity;
/// Off at every start and not saved: the player shows the controls once in the game, if they want them.
@property (nonatomic, assign) BOOL controlsEnabled;
/// True in a level or when the game cannot say. Not saved: it follows the game (SKTouchControlOverlay
/// applyCombatState:).
@property (nonatomic, assign) BOOL actionBarVisible;
/// Version of the default this layout was made from; 0 (saved before it existed) is older than any, lighting Reset
/// Layout's mark.
@property (nonatomic, assign) NSInteger defaultVersion;
@property (nonatomic, assign) CGFloat renderScale;
@property (nonatomic, strong) NSMutableArray<SKControlNode *> *nodes;

+ (instancetype)defaultLayout;
+ (instancetype)loadLayout;
- (void)save;
@end

/// See SKLayoutShare.h: only the arrangement moves; what a control sends is never read from a shared layout.
@interface SKTouchLayout (Sharing)
+ (NSSet<NSString *> *)knownNodeIds;
- (SKSharedLayout *)sharedLayoutNamed:(NSString *)name;
/// Nil means the built-in default arrangement. The combat buttons keep following the game; an unmentioned node takes
/// its default; `controlsEnabled` and `renderScale` are left alone. Doesn't save.
- (void)applySharedLayout:(SKSharedLayout *)shared;
@end

extern const CGFloat SKMinOpacity;
extern const CGFloat SKDefaultOpacity;
/// Bumped when the default layout changes in a way worth trying: older layouts get a mark on Reset Layout.
extern const NSInteger SKDefaultLayoutVersion;
extern const CGFloat SKMinRenderScale;
extern const CGFloat SKMaxRenderScale;
extern const CGFloat SKMinNodeScale;
extern const CGFloat SKMaxNodeScale;

/// Fractions of the surface width (height for y); the chrome row lines up beside ESC, so it reads these too.
extern const CGFloat SKEscXPercent;
extern const CGFloat SKEscYPercent;
extern const CGFloat SKButtonWidthPercent;
