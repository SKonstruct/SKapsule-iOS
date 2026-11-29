#import <Foundation/Foundation.h>

// Graphics settings beside the resolution slider (which lives in the touch layout): the FPS counter,
// sharpening and Sharp HUD, and the decisions made from them. Header-only so `make test` covers the
// decisions. The native pass (skgfx.c) uses the same formulas: keep them in step. SKapsule (Android)
// has the same settings and rules in GfxSettings.kt.

static inline BOOL SKGfxShowFps(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:@"gfx_show_fps"];
    return value ? [value boolValue] : YES;
}

static inline void SKGfxSetShowFps(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_show_fps"];
}

/// The game's mouse cursor drawn on screen (on by default): it shows where a tap will land.
static inline BOOL SKShowMouseCursor(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:@"show_mouse_cursor"];
    return stored ? [stored boolValue] : YES;
}

static inline void SKSetShowMouseCursor(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"show_mouse_cursor"];
}

static inline int SKGfxSharpenPercent(void) {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:@"gfx_sharpen_percent"];
    return value < 0 ? 0 : (value > 100 ? 100 : (int)value);
}

static inline void SKGfxSetSharpenPercent(int percent) {
    [NSUserDefaults.standardUserDefaults setInteger:(percent < 0 ? 0 : (percent > 100 ? 100 : percent))
                                             forKey:@"gfx_sharpen_percent"];
}

/// The Resolution slider normally stops at 60%, the floor the game's UI is known to lay out at (below roughly 578 px
/// of surface height it does not, unless Sharp HUD keeps the HUD at full size). This lets it go to 30%.
static inline BOOL SKGfxUnlockLowResolutions(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"gfx_unlock_low_res"];
}

static inline void SKGfxSetUnlockLowResolutions(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_unlock_low_res"];
}

/// The slider's floor (as Android's TouchControlManager.minRenderScale).
static inline float SKGfxMinRenderScale(BOOL unlocked) {
    return unlocked ? 0.3f : 0.6f;
}

static inline BOOL SKGfxSharpHud(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"gfx_sharp_hud"];
}

static inline void SKGfxSetSharpHud(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_sharp_hud"];
}

/// The shader effects (ambient occlusion, bloom, colour grading on the 3D scene; skgfx.c). Off by default and
/// experimental; they need OpenGL ES 3 or the depth-texture extensions and do nothing without them.
static inline BOOL SKGfxShaderEffects(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"gfx_shader_effects"];
}

static inline void SKGfxSetShaderEffects(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_shader_effects"];
}

/// Sharp HUD only changes anything while the scene is smaller than the window.
static inline BOOL SKGfxSharpHudApplies(float scale) {
    return scale < 0.999f;
}

/// Whether the game draws offscreen (sharpening, Sharp HUD or the shader effects asked for) instead of into a
/// layer that Core Animation upscales.
static inline BOOL SKGfxUsesOffscreen(float scale, int sharpenPercent, BOOL sharpHud, BOOL shaderEffects) {
    return sharpenPercent > 0 || (sharpHud && SKGfxSharpHudApplies(scale)) || shaderEffects;
}

/// As the native pass rounds it: per mille, half up, at least 1.
static inline int SKGfxScaled(int size, float scale) {
    if (scale < 0.25f) scale = 0.25f;
    if (scale > 1.0f) scale = 1.0f;
    int perMille = (int)(scale * 1000.0f + 0.5f);
    long long value = ((long long)size * perMille + 500) / 1000;
    return value < 1 ? 1 : (int)value;
}

/// The size the game should believe its window is, for a native drawable of w x h with the offscreen
/// path on: the full size with Sharp HUD (its own full-size layer), otherwise the scene's. The shader effects never
/// change it (skgfx.h, "the size rule").
static inline void SKGfxGameSize(int w, int h, float scale, BOOL sharpHud, int *gameW, int *gameH) {
    if (sharpHud && SKGfxSharpHudApplies(scale)) {
        *gameW = w;
        *gameH = h;
    } else {
        *gameW = SKGfxScaled(w, scale);
        *gameH = SKGfxScaled(h, scale);
    }
}
