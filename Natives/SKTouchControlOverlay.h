#import <UIKit/UIKit.h>
#import "SKTouchControls.h"

@class SKTouchControlOverlay;

@protocol SKTouchControlOverlayDelegate <NSObject>
/// Fired when the user finishes dragging the resolution slider (not while dragging, so the
/// framebuffer isn't rebuilt on every step).
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeRenderScale:(CGFloat)renderScale;
@optional
/// Sharpening or Sharp HUD changed (read them back from SKGfxSettings.h): the surface and the native pass follow.
- (void)touchOverlayDidChangeGfx:(SKTouchControlOverlay *)overlay;
/// The FPS counter was switched on or off.
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeFpsVisible:(BOOL)visible;
/// "Avoid screen edges" was switched (the default `avoid_screen_edges` holds it): the host re-insets the play area.
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeAvoidEdges:(BOOL)avoid;
/// The mouse cursor was switched on or off (read it back from SKGfxSettings.h).
- (void)touchOverlay:(SKTouchControlOverlay *)overlay didChangeCursorVisible:(BOOL)visible;
/// Appearance changed (opacity, Show Controls). The host uses it to keep the
/// chrome buttons in step; without it they only catch up on the next layout pass.
- (void)touchOverlayDidChangeAppearance:(SKTouchControlOverlay *)overlay;
@end

@interface SKTouchControlOverlay : UIView
@property (nonatomic, strong, readonly) SKTouchLayout *layout;
@property (nonatomic, assign, readonly, getter=isEditing) BOOL editing;
@property (nonatomic, weak) id<SKTouchControlOverlayDelegate> delegate;

- (void)toggleEditMode;

/// The opacity the controls are drawn at right now: the layout's own, raised while the editor is arranging them.
/// The chrome buttons use it too, so they always read like the other buttons.
- (CGFloat)effectiveOpacity;

/// Set by the host (the standalone editor and the game) to open the layout library (presets,
/// export, import); setting it is what reveals the panel's "Layouts…" button.
@property (nonatomic, copy) void (^layoutLibraryHandler)(void);

/// Replaces the arrangement with a shared layout (nil = the built-in default), keeping
/// `controlsEnabled` and the render scale, then saves and refreshes the panel.
- (void)applySharedLayout:(SKSharedLayout *)shared;

/// The game reported where the player is (SKNativeBridge.combatState): 0 not in a level, 1 in a level, -1 unknown. The
/// combat buttons show in a level and when it is unknown; outside a level only ESC and the sticks do.
- (void)applyCombatState:(int)state;

/// Same for "Show Controls": the chrome eye button and the editor switch drive one setting.
@property (nonatomic, assign, readonly) BOOL controlsEnabled;
- (BOOL)toggleControlsEnabled;

/// Opens the editor's Settings page (the launcher's Graphics Settings); a no-op unless the editor is open.
- (void)showSettingsPage;
@end

/// Gives the game a fresh Strafe press if the Strafe button is latched (see the overlay's comment).
void SKStrafeReassert(void);

/// A finger is on (YES) or has left (NO) the game screen: Strafe is held for its duration plus a moment.
void SKStrafeSetTapping(BOOL on);
