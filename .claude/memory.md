# Project memory: SKapsule-iOS

Durable facts and gotchas that the code, README and CHANGELOG do not carry. Conclusions only; update in the same pass as the change.

## Licence and history
- GPL-3.0, not MIT: `dyld_bypass_validation.m`, `utils.m/.h` and `assets/skapsule-jit.js` are adapted from Amethyst-iOS (GPL-3.0). The Android app and the bootstrap/frenchpress forks stay MIT, which GPL-3.0 can include.
- History was squashed to one commit to drop device identifiers and local paths. Never add UDIDs, device IDs, home paths or personal email to commits or docs; `make deploy` needs `DEVICE_ID=` explicitly.

## JIT on iOS 26 (as of 2026-11)
- Bundles the JDK-25 JIT JRE (server build, `MirrorMappedCodeCache`). On TXM devices (A17+) JIT needs a debugger (StikJIT) running `assets/UniversalJIT26.js`, which services the VM's `brk #0x69` (`BreakGetJITMapping`) codegen syscall; plain JIT-enable is not enough.
- Pieces: exported `DeviceHasTXM()` and the `XNU_HAS_TXM` env (`utils.m`, `JavaLauncher.m`) so libjvm takes the TXM path; the script is staged into the app Documents for the user to import and assign in StikJIT; libjli `main()` re-entry is forwarded into `JLI_Launch` (`main.m`); a wait-for-JIT gate in `GameViewController`; a home-screen JIT pill in `LauncherViewController`; `-XX:+MirrorMappedCodeCache` on iOS 26+.
- Xcode's lldb cannot run the script, so it always crashes at `BreakGetJITMapping`: launch through StikJIT with the script assigned.
- Repackage a new JIT JRE under a `jre25/` prefix and graft `include/` headers from the previous one.

## Releases and distribution
- Releases come from the manual "Release iOS" workflow with a version (builds, then creates the tag and release together; a failed build leaves no tag), never from a tag push. The workflow needs `contents: write`. Build workflows are reusable (`workflow_call` with `version`).
- The AltStore/SideStore source is the public `SirDank/sources` repo (one `apps.json` for all the owner's iOS apps; its URL is permanent). `scripts/update-source.sh <ipa> <tag> <apps.json>` adds a release. Minimum iOS is 17.4 everywhere (JIT needs it).

## Shared pieces (also used by SKapsule)
- `external/bootstrap`, `external/frenchpress`, `external/skgfx` are forks shared with the Android app. Commit once on the fork's `main`, then point both apps at that commit. Keep the layout share fixtures identical (`Natives/Tests/fixtures/` here, `src/test/resources/` there).
- New iOS `.m` files must also go in `Natives/CMakeLists.txt`, then run `xcodegen generate`.
- `make sim-build` does not rebuild the bootstrap jar: run `scripts/build-bootstrap.sh` first.

## Steam sign-in, combat buttons, Discord, layout share, cursor (as of 2026-11-30)
- Same mechanisms as the Android app (see its `.claude/memory.md`). iOS specifics: the sign-in shows in portrait via `signInInPortrait`; combat buttons were only syntax-checked with clang, never run on a device; the cursor goes `glfw_ios.m` -> notification -> `GameViewController`; layout share is `Natives/SKLayoutShare.{h,m}` and `SKLayoutLibrary.{h,m}` plus a category in `SKTouchControls`; `make test` guards the format.
- The iOS simulator checked the editor UI only; in-game floating sticks and the Layouts library were not run on a device.

## Simulator tips
- idb taps on `UISwitch` need `--duration 0.25`.
- The app reads prefs from its container plist: terminate it, `plutil -replace gfx_shader_effects -bool YES|NO <container>/Library/Preferences/com.skonstruct.skapsule.plist` (container via `xcrun simctl get_app_container booted com.skonstruct.skapsule data`), then `make sim-run`. `simctl spawn defaults` does not reach the app.
- `sim-run` resumes the account's last expedition.

## Shader effects (skgfx mobile) (as of 2026-11-29)
- Off by default. A past "black blobs" bug came from the effect chain writing the graded picture back into the scene while the game does not redraw every pixel each frame; the fix snapshots the raw scene before the write-back and restores it after present. ES3 depth-stencil textures use sized `GL_DEPTH24_STENCIL8`; mediump broke the grade, keep highp. Not measured on a real GPU.

## Mods page (as of 2026-12-15)
- `SKModsViewController` (UIKit) plus Foundation-only `SKModsState`/`SKModsScan`/`SKModsImport`/`SKModsList` port Android's Mods page with identical rules (`.skapsule-mods.json`, presets, fingerprint, cancellable sync with claims). The pack manifest stays in NSUserDefaults (`mod_sync_files`), not a file; `SKModManager syncedFileNames` exposes it.
- `SKModManager` apply uses only enabled mods (`.zip`, `.jar`, `.modpack`) in saved or automatic order; error code 12 = damaged state file, 13 = GitHub rate limit (neither is reported to Sentry).
- Strings: the Mods page's iOS keys are the English text converted from Android's `mods_*` (`%1$s`→`%1$@`, `%1$d`→`%1$ld`); translations were derived from Android's.
- `make native` and `make test` pass. Run in the simulator (list, switches, filters, modpack card, Controls editor with the E button); the Files picker, long-press select and a real apply were not run. The simulator build needs `out/cacio/cacio-shared.jar`, the frenchpress and LWJGL jars and `scripts/build-bootstrap.sh` first (`build-cacio-ios.sh`, `build-frenchpress-ios.sh`, `build-lwjgl3-ios.sh`).
- News card: title and body at the top, status chip top right (`newsPageForItem:`); the title's trailing edge is `<=` the chip's leading edge, or the chip stretches across the card.
- `Natives/build/CMakeCache.txt` can point at an old checkout path; deleting that one generated file fixes `make native`.

## Pack preset and player count (as of 2026-12-17)
- The "SirDank's Modpack" preset = (synced ∪ known pack names) ∩ present. `mods_pack_names` records every name the remote pack listed at the last status check; it is never a claim, so nothing is deleted because of it (files that merely matched stay the player's).
- Home player count: Knight Launcher service `playerCount` (`flamingo...:6060/player-count/history/`, cleartext allowed for that host) first, Steam count x 1.4 only as fallback; the tap breakdown exists only for the fallback. SKradle works the same way.

## Splash and loader (as of 2026-12-17)
- `Info.plist` uses the `UILaunchScreen` dictionary (`LaunchLogo` image, `LaunchBackground` colour #161616 in `Assets.xcassets`), not a storyboard; the old `LaunchScreen` storyboard name pointed at a file that did not exist. The PNGs are the glyph at 90 pt wide, rendered from `brand/icon/logo.svg`.
- `SKBrandLogoView` (`SKBrandLogo.{h,m}`, path data generated from the same svg) is the one animation. `LauncherViewController` installs a splash overlay once per process (skipped under Reduce Motion): loop, then flash and lift as the home subviews rise in y order. `GameViewController`'s boot overlay uses the view as `spinner` (`startAnimating` = intro then loop). New `.m` files go in `CMakeLists.txt` and need `xcodegen generate`.
- Verified in the simulator with a recording (cold start to home). The boot overlay was only built, not run to the first frame; not run on a device.

## Event effects (as of 2026-12-17)
- `SKEventTheme` keeps the running event's window in NSUserDefaults (`event_theme_*`), set from `SKNewsFetch` by title keyword (Winterfest); `syncOnHost:` inserts `SKSnowView` right above the ground picture (index 1) and starts or pauses it; `setGlass:onCard:` swaps a card's fill for a `UIVisualEffectView`. Home, Mods and Web Tools call it in viewWillAppear and pause in viewWillDisappear. The splash targets skip the snow view.
- `SKSnowView`: 90 flake CALayers moved by a CADisplayLink (30 fps in Low Power Mode), CoreMotion gravity mapped per interface orientation; off under Reduce Motion and while the app is inactive. CoreMotion is in `CMakeLists.txt` and `project.yml`. Sidebar switch "Event effects" (`event_effects`, default on).
- Winterfest snow cap: `SKGlassView` adds a gradient-masked white stroke layer on the top edge when the running kind is winterfest. `SKSnowCapView` (corner radius found by walking up to the card, since a glass cap sits in the blur's contentView) is also added by `setSnowCap:onView:` to Launch, the coffee button, the news card and selected filter pills. Blur is not simulator-limited: the backdrop is near-flat, so `SKGlassView` draws soft enlarged flake dots (`SKSnowListener`, fed by `SKSnowView`) inside the card. A glass view re-sends itself to the back in layoutSubviews, since buttons add title/image views lazily above it.
- Boot overlay background is the game's own loading picture (`BootBackground` = readyroom, `BootBackgroundWinterfest` = grinchlinassault, from `rsrc/ui/loading/images`); `+bootBackgroundName` picks by running event. Landscape: each side's controls are one layout guide centred on the screen.
- Verified in the simulator (Home); no gyro there, so tilt was not seen. Not measured on a device.
- MobileBuildMCP was considered and not added: `scripts/sim` and `make` already cover build/run, and the project forbids new dependencies without asking.

## Graphics baseline work (as of 2026-12-17)
- Same test setup and findings as the Android memory: compat mode off, quality HIGH, skgfx effects off. Prefs live in the app's `SKAPSULE_HOME/.userPrefs/.java/.userPrefs/projectx/prefs.xml`. Graphics issues seen so far are identical on both platforms, so they come from the shared pieces (gl4es, the game's GLSL, skgfx).
- Strafe goes out as R3 (button 10) and key C (67). Haptic feedback is a sidebar switch. The news strip is [last, items, first] so it wraps both ways.
- Root cause of the compat-off character artifacts (gl4es, shared by both apps): the game binds its own skin attributes (`boneIndices`, `boneWeights`) to 9 and 10 with `glBindAttribLocation`, but the driver put them on 3 and 4 (the colour arrays) and the FPE-derived program re-bound them straight at the driver, so gl4es's link step (`bind_user_attribs`) overrode them. Now an app bind is kept across links (the derived program records its binds) and only unbound user attributes get slots 6, 7, 1. The halfVector uniform is a vec4 (size 4). Diagnose with logging `glGetAttribLocation`/`glBindAttribLocation` and the enabled arrays per draw.
- Still seen after this: white fragments around some players' capes or wings, the smeared blue character-select background, Slayin-Hunter's body missing in character select. A texture-format GL error (`GL2Encoder.cpp(5406)`, an unsized or non-renderable internalformat) shows once per scene load on the emulator; the gl4es trace blames the next call.
- `auto_target=false` is also added to an existing prefs.xml that lacks the key.
