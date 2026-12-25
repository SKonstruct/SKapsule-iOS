#import <Foundation/Foundation.h>

// FPS counter, sharpening and Sharp HUD, and the decisions made from them. Header-only so `make test` covers them.
// skgfx.c uses the same formulas (keep in step), and Android has them in GfxSettings.kt.

static inline BOOL SKGfxShowFps(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:@"gfx_show_fps"];
    return value ? [value boolValue] : YES;
}

static inline void SKGfxSetShowFps(BOOL on) { [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_show_fps"]; }

static inline BOOL SKShowMouseCursor(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:@"show_mouse_cursor"];
    return stored ? [stored boolValue] : YES;
}

static inline void SKSetShowMouseCursor(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"show_mouse_cursor"];
}

/// Keeps the shader effects, the event effects and haptics off, whatever their switches say.
static inline BOOL SKLowPowerMode(void) { return NSProcessInfo.processInfo.lowPowerModeEnabled; }

/// Every control at once, on by default; each also has its own switch (SKControlNode.hapticsOff) and the system's still applies.
static inline BOOL SKHapticsEnabled(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:@"haptics_enabled"];
    return stored ? [stored boolValue] : YES;
}

static inline void SKSetHapticsEnabled(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"haptics_enabled"];
}

static inline int SKGfxSharpenPercent(void) {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:@"gfx_sharpen_percent"];
    return value < 0 ? 0 : (value > 100 ? 100 : (int)value);
}

static inline void SKGfxSetSharpenPercent(int percent) {
    [NSUserDefaults.standardUserDefaults setInteger:(percent < 0 ? 0 : (percent > 100 ? 100 : percent))
                                             forKey:@"gfx_sharpen_percent"];
}

/// The slider stops at 60%: below about 578 px of surface height the game's UI does not lay out (unless Sharp HUD keeps
/// the HUD full size). This allows 30%.
static inline BOOL SKGfxUnlockLowResolutions(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"gfx_unlock_low_res"];
}

static inline void SKGfxSetUnlockLowResolutions(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_unlock_low_res"];
}

static inline float SKGfxMinRenderScale(BOOL unlocked) { return unlocked ? 0.3f : 0.6f; }

static inline BOOL SKGfxSharpHud(void) { return [NSUserDefaults.standardUserDefaults boolForKey:@"gfx_sharp_hud"]; }

static inline void SKGfxSetSharpHud(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_sharp_hud"];
}

/// On by default; need OpenGL ES 3 or the depth-texture extensions, else nothing happens.
static inline BOOL SKGfxShaderEffects(void) {
    NSNumber *stored = [NSUserDefaults.standardUserDefaults objectForKey:@"gfx_shader_effects"];
    return stored ? stored.boolValue : YES;
}

static inline void SKGfxSetShaderEffects(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:@"gfx_shader_effects"];
}

/// How much the shader effects do: 0 low, 1 medium (the default), 2 high, 3 ultra (skgfx_fx_quality). Each step costs more GPU time.
enum { SKGfxDefaultFxQuality = 1 };

static inline int SKGfxFxQuality(void) {
    NSNumber *stored = [NSUserDefaults.standardUserDefaults objectForKey:@"gfx_fx_quality"];
    NSInteger value = stored ? stored.integerValue : SKGfxDefaultFxQuality;
    return value < 0 ? 0 : (value > 3 ? 3 : (int)value);
}

static inline void SKGfxSetFxQuality(int quality) {
    [NSUserDefaults.standardUserDefaults setInteger:(quality < 0 ? 0 : (quality > 3 ? 3 : quality)) forKey:@"gfx_fx_quality"];
}

static inline BOOL SKGfxSharpHudApplies(float scale) { return scale < 0.999f; }

/// Offscreen when sharpening, Sharp HUD or the shader effects are on, else into a layer Core Animation upscales.
static inline BOOL SKGfxUsesOffscreen(float scale, int sharpenPercent, BOOL sharpHud, BOOL shaderEffects) {
    return sharpenPercent > 0 || (sharpHud && SKGfxSharpHudApplies(scale)) || shaderEffects;
}

static inline int SKGfxScaled(int size, float scale) {
    if (scale < 0.25f) scale = 0.25f;
    if (scale > 1.0f) scale = 1.0f;
    int perMille = (int)(scale * 1000.0f + 0.5f);
    long long value = ((long long)size * perMille + 500) / 1000;
    return value < 1 ? 1 : (int)value;
}

/// Full size with Sharp HUD (its own full-size layer), else the scene's; the shader effects never change it (skgfx.h,
/// "the size rule").
static inline void SKGfxGameSize(int w, int h, float scale, BOOL sharpHud, int *gameW, int *gameH) {
    if (sharpHud && SKGfxSharpHudApplies(scale)) {
        *gameW = w;
        *gameH = h;
    } else {
        *gameW = SKGfxScaled(w, scale);
        *gameH = SKGfxScaled(h, scale);
    }
}
