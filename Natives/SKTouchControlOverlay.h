#import <UIKit/UIKit.h>
#import "SKTouchControls.h"

@class SKTouchControlOverlay;

@protocol SKTouchControlOverlayDelegate <NSObject>
/// On release, not while dragging: the framebuffer is not rebuilt on every step.
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeRenderScale:(CGFloat)renderScale;
@optional
/// Read back from SKGfxSettings.h.
- (void)touchOverlayDidChangeGfx:(SKTouchControlOverlay *)overlay;
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeFpsVisible:(BOOL)visible;
/// The host re-insets the play area.
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeAvoidEdges:(BOOL)avoid;
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeCursorVisible:(BOOL)visible;
/// Opacity or Show Controls changed; keeps the chrome buttons in step (else they catch up on the next layout).
- (void)touchOverlayDidChangeAppearance:(SKTouchControlOverlay *)overlay;
@end

@interface SKTouchControlOverlay : UIView
@property (nonatomic, strong, readonly) SKTouchLayout *layout;
@property (nonatomic, assign, readonly, getter=isEditing) BOOL editing;
@property (nonatomic, weak) id<SKTouchControlOverlayDelegate> delegate;

- (void)toggleEditMode;

/// The layout's own, raised while the editor arranges; the chrome buttons use it too.
- (CGFloat)effectiveOpacity;

/// Setting it reveals the panel's "Layouts…" button.
@property (nonatomic, copy) void (^layoutLibraryHandler)(void);

/// Nil = built-in default. Keeps `controlsEnabled` and the render scale, saves, refreshes the panel.
- (void)applySharedLayout:(SKSharedLayout *)shared;

/// SKNativeBridge.combatState: 0 not in a level, 1 in a level, -1 unknown (buttons then show).
- (void)applyCombatState:(int)state;

@property (nonatomic, assign, readonly) BOOL controlsEnabled;
- (BOOL)toggleControlsEnabled;
/// The launcher's editor: nothing to play, so the controls are always shown and the switch would do nothing.
- (void)alwaysShowControls;

- (void)showSettingsPage;
@end

void SKStrafeReassert(void);

void SKStrafeSetTapping(BOOL on);
