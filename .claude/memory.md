# Project memory: SKapsule-iOS

Durable facts and gotchas that the code, README and CHANGELOG do not carry. Conclusions only; update in the same pass as the change.

## Licence and history
- GPL-3.0, not MIT: `dyld_bypass_validation.m`, `utils.m/.h` and `assets/skapsule-jit.js` are adapted from Amethyst-iOS (GPL-3.0). The Android app is PolyForm Noncommercial (not shippable inside this app as-is); bootstrap, frenchpress and skgfx are MPL-2.0, which GPL-3.0 can include (never add MPL Exhibit B). Names, logo and icons are all rights reserved.
- History was squashed to one commit to drop device identifiers and local paths. Never add UDIDs, device IDs, home paths or personal email to commits or docs; `make deploy` needs `DEVICE_ID=` explicitly.

## JIT on iOS 26 (as of 2026-11)
- Bundles the JDK-25 JIT JRE (server build, `MirrorMappedCodeCache`). On TXM devices (A17+) JIT needs a debugger (StikJIT) running `assets/UniversalJIT26.js`, which services the VM's `brk #0x69` (`BreakGetJITMapping`) codegen syscall; plain JIT-enable is not enough.
- Pieces: exported `DeviceHasTXM()` and the `XNU_HAS_TXM` env (`utils.m`, `JavaLauncher.m`) so libjvm takes the TXM path; the script is staged into the app Documents for the user to import and assign in StikJIT; libjli `main()` re-entry is forwarded into `JLI_Launch` (`main.m`); a wait-for-JIT gate in `GameViewController`; a home-screen JIT pill in `LauncherViewController`; `-XX:+MirrorMappedCodeCache` on iOS 26+.
- `skInstallJITTrapGuard` must never skip `brk #0x69` (SKAPSULE-IOS-3: SIGBUS in `call_stub`, the mapping is not executable). It repeats it every second until a debugger answers (2026-12-27; checked on macOS with lldb, not on a phone).
- Xcode's lldb cannot run the script, so it always crashes at `BreakGetJITMapping`: launch through StikJIT with the script assigned.
- Repackage a new JIT JRE under a `jre25/` prefix and graft `include/` headers from the previous one.

## Sideloading and the loopback VPN (as of 2026-12-27)
- LocalDevVPN left the App Store about 2026-12-09. StikDebug and BariStore moved to Clash Mi with a small profile; so did we (rules in `docs/ENGINEERING.md`). Not run on a phone with our helper yet.
- The README recommends SideStore (through iloader), AltStore Classic, Sideloadly, and SideInstaller for no computer (its a-Shell tool siboot installs SideStore with the player's own Apple ID; its site also offers shared company certificates and sells others, which we tell players to skip), with BariStore as the newer alternative. Left out on purpose: Esign (closed source, shared certificates, loses `get-task-allow`), ForgeSign (small, needs signing itself), SignTools (self-hosted server), BuildBox (developer tool), Feather (needs a paid certificate), Impactor (archived).
- Apple changes its sign-in often (-20970, -29004, 503): check the tools' issue lists before blaming SKapsule.
- iloader does not know SKapsule, so players export the pairing file. A pull request there would add a **Place** button.
- Simulator check of JIT Setup without a helper: attach lldb and present `+[SKJITSetupViewController sheetStartingAt:]`; a stand-in app that claims `clashmi://` shows the other states.

## Releases and distribution
- Releases come from the manual "Release iOS" workflow with a version (builds, then creates the tag and release together; a failed build leaves no tag), never from a tag push. The workflow needs `contents: write`. Build workflows are reusable (`workflow_call` with `version`).
- The AltStore/SideStore source is the public `SirDank/sources` repo (one `apps.json` for all the owner's iOS apps; its URL is permanent). `scripts/update-source.sh <ipa> <tag> <apps.json>` adds a release. Minimum iOS is 17.4 everywhere (JIT needs it).

## Shared pieces (also used by SKapsule)
- `external/bootstrap`, `external/frenchpress`, `external/skgfx` are forks shared with the Android app. Commit once on the fork's `main`, then point both apps at that commit. Keep the layout share fixtures identical (`Natives/Tests/fixtures/` here, `src/test/resources/` there).
- New iOS `.m` files must also go in `Natives/CMakeLists.txt`, then run `xcodegen generate`.
- `make sim-build` does not rebuild the bootstrap jar: run `scripts/build-bootstrap.sh` first.
- `external/caciocavallo17` is already the Java 25 port (branch `java-25`, from AngelAuraMC's); the 17 is only its old name, so no `caciocavallo25` repo is needed. The original project (`CaciocavalloSilano/caciocavallo`) has its own JDK 25 build since 2.0 (2026-05), without the phone parts and split off in 2022: not a drop-in. Forks run no workflows until Actions is switched on by hand in the repo's Actions tab.

## Steam sign-in, combat buttons, Discord, layout share, cursor (as of 2026-11-30)
- Same mechanisms as the Android app (see its `.claude/memory.md`). iOS specifics: the sign-in shows in portrait via `signInInPortrait`; combat buttons were only syntax-checked with clang, never run on a device; the cursor goes `glfw_ios.m` -> notification -> `GameViewController`; layout share is `Natives/SKLayoutShare.{h,m}` and `SKLayoutLibrary.{h,m}` plus a category in `SKTouchControls`; `make test` guards the format.
- The iOS simulator checked the editor UI only; in-game sticks and the Layouts library were not run on a device.

## Simulator tips
- idb taps on `UISwitch` need `--duration 0.25`.
- The app reads prefs from its container plist: terminate it, `plutil -replace gfx_shader_effects -bool YES|NO <container>/Library/Preferences/com.skonstruct.skapsule.plist` (container via `xcrun simctl get_app_container booted com.skonstruct.skapsule data`), then `make sim-run`. `simctl spawn defaults write` goes to a device-level file that the app reads only when its own file lacks the key, so a forgotten test value there hides a default: `defaults delete` it afterwards.
- `sim-run` resumes the account's last expedition.

## Shader effects (skgfx mobile) (as of 2026-11-29)
- Off by default and labelled experimental (owner decision 2026-12-25, reversing the same day's "on by default"; a saved choice is kept). The switch and the quality slider are in the settings dialog of the touch controls (`SKTouchControlOverlay`), not the side menu (360 pt wide, clear of the Dynamic Island); greyed out in Low Power Mode. A past "black blobs" bug came from the effect chain writing the graded picture back into the scene while the game does not redraw every pixel each frame; the fix snapshots the raw scene before the write-back and restores it after present. ES3 depth-stencil textures use sized `GL_DEPTH24_STENCIL8`; mediump broke the grade, keep highp. Not measured on a real GPU.
- Compatibility mode off and `render_effects` on are set once per install (`SKGamePrefs.h`, marker `.skapsule-graphics-set`; owner decision 2026-12-25). `render_quality` starts at LOW and is never changed for a returning player (owner decision 2026-12-26). Shader effects start off, and the shader quality starts at Low. Not measured on a phone.
- Medium, High and Ultra with shadows, lamp light and reflections ran in the simulator's live Arcade, switched in the settings dialog, no shader errors (0 to 2 fps on its software renderer).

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
- `SKBrandLogoView` (`SKBrandLogo.{h,m}`, path data generated from the same svg) is the one animation. `LauncherViewController` plays the opening once per process (skipped under Reduce Motion): its own `titleLogo` loops in the middle, flies to its place (`playDock`), the title slides out from behind it and the home subviews rise in y order (the ground picture stays put). While it runs only the rise sets the Launch button's alpha. `GameViewController`'s boot overlay uses the view as `spinner` (`startAnimating` = intro then loop). New `.m` files go in `CMakeLists.txt` and need `xcodegen generate`.
- Verified in the simulator with a recording (cold start to home). The boot overlay was only built, not run to the first frame; not run on a device.

## Event effects (as of 2026-12-17)
- `SKEventTheme` keeps the running event's window in NSUserDefaults (`event_theme_*`), set from `SKNewsFetch` by title keyword (Winterfest); `syncOnHost:` inserts `SKSnowView` right above the ground picture (index 1) and starts or pauses it; `setGlass:onCard:` swaps a card's fill for a `UIVisualEffectView`. Home, Mods and Web Tools call it in viewWillAppear and pause in viewWillDisappear. The splash targets skip the snow view.
- `SKSnowView`: 90 flake CALayers moved by a CADisplayLink, CoreMotion gravity mapped per interface orientation; off under Reduce Motion and while the app is inactive. CoreMotion is in `CMakeLists.txt` and `project.yml`. Sidebar switch "Event effects" (`event_effects`, default on).
- `SKEventMusic` plays the event's music (data asset `EventMusicWinterfest`) from the home screen until the game renders.
- Low Power Mode (`SKLowPowerMode()`) holds back shader effects, event effects and haptics, live in the game too. The simulator has no such mode: fake it with lldb by replacing `isLowPowerModeEnabled` on `_NSSwiftProcessInfo` and posting the notification.
- Winterfest snow cap: `SKGlassView` adds a gradient-masked white stroke layer on the top edge when the running kind is winterfest. `SKSnowCapView` (corner radius found by walking up to the card, since a glass cap sits in the blur's contentView) is also added by `setSnowCap:onView:` to Launch, the coffee button, the news card and selected filter pills. Blur is not simulator-limited: the backdrop is near-flat, so `SKGlassView` draws soft enlarged flake dots (`SKSnowListener`, fed by `SKSnowView`) inside the card. A glass view re-sends itself to the back in layoutSubviews, since buttons add title/image views lazily above it.
- Boot overlay background is the game's own loading picture (`BootBackground` = readyroom, `BootBackgroundWinterfest` = grinchlinassault, from `rsrc/ui/loading/images`); `+bootBackgroundName` picks by running event. Landscape: each side's controls are one layout guide centred on the screen.
- Verified in the simulator (Home); no gyro there, so tilt was not seen. Not measured on a device.
- MobileBuildMCP was considered and not added: `scripts/sim` and `make` already cover build/run, and the project forbids new dependencies without asking.

## Graphics baseline work (as of 2026-12-17)
- Same test setup and findings as the Android memory: compat mode off, quality HIGH, skgfx effects off. Prefs live in the app's `SKAPSULE_HOME/.userPrefs/.java/.userPrefs/projectx/prefs.xml`. Graphics issues seen so far are identical on both platforms, so they come from the shared pieces (gl4es, the game's GLSL, skgfx).
- Strafe goes out as key C (67) only, bound by the shared bootstrap when the scheme has no key; the button is retired, the logic stays (see the Android memory). Haptics: a global sidebar switch (`haptics_enabled`) and one per control (`hapticsOff`). The news strip is [last, items, first] so it wraps both ways; its pages carry only text, the picture is `SKNewsArtView`'s (rules in `docs/ENGINEERING.md`).
- Root cause of the compat-off character artifacts (gl4es, shared by both apps): the game binds its own skin attributes (`boneIndices`, `boneWeights`) to 9 and 10 with `glBindAttribLocation`, but the driver put them on 3 and 4 (the colour arrays) and the FPE-derived program re-bound them straight at the driver, so gl4es's link step (`bind_user_attribs`) overrode them. Now an app bind is kept across links (the derived program records its binds) and only unbound user attributes get slots 6, 7, 1. The halfVector uniform is a vec4 (size 4). Diagnose with logging `glGetAttribLocation`/`glBindAttribLocation` and the enabled arrays per draw.
- White fragments around capes or wings were fixed later (see Skinned bodies, the rest of it); the blue blocks and grey logo on the logon screen come from SirDank's modpack (`logon.zip`, `Grey_ui.zip`), not a fault. The once-per-scene-load `GL2Encoder.cpp(5406)` error was gl4es calling `glGenerateMipmap` at the first draw on a texture nothing had been uploaded to (`texture_params.c`); it is skipped for such textures now.
- Skinned-body root cause (gl4es, fixed 2026-12-18): this driver (emulator ANGLE translator) drops `glUniformMatrix4fv` calls that target array elements past the first, and the game uploads `boneMatrices[i]` one element at a time, so only bone 0 landed and bodies collapsed or exploded. `GoUniformMatrix4fv` now sends the whole cached array through its base location (`uniform_t.elem`/`arrsize`). Found by reading values back with `glGetUniformfv` after each upload; attribute layout, indices and weights were fine. Not checked on a real device GPU. Only mat4 arrays are handled; other array uniforms (vec4, float) may have the same problem.
- `auto_target=false` is also added to an existing prefs.xml that lacks the key.

## Silverweave editor mode (as of 2026-12-18; next release after 2.1.0)
- Same design as SKapsule's (its memory has the details): the sidebar "Silverweave" button (`onSilverweave`) fetches SKradle's `editors` release, `SKEditorsPack` keeps `skradle-editors-mobile.jar` (the `mobile_jar` of `editors.json`; a release without it is refused) under `$SKAPSULE_USER_HOME/.local/share/skapsule-editors`, and `GameViewController.editorClass` starts the bootstrap with `SK_EDITOR_CLASS`/`SK_EDITOR_JAR` (JavaLauncher puts the game's pcode jar on the class path and runs from `sk/`).
- The shared bootstrap/cacio/gl4es changes are the same files as SKapsule's. `nativeAwtFrame` posts `SKAwtFrameDidChange` (a UIImage for `awtView`), `nativeCanvasRect` calls gl4es' `gl4es_skgfx_set_canvas_rect` by `dlsym`. The drawable is shrunk (`editorRenderScale` = 1 / (screen scale / 1.5)), the edge margins are off, touch controls are hidden, two fingers are the wheel.
- Verified: the Objective-C compiles against the iPhoneOS SDK (`-fsyntax-only`), `make test` host tests for the manifest, the bootstrap jar builds. Not run: a device or simulator build, the download, the overlay, scale, scroll or keys on iOS.

## LWJGL 3.4.3 (as of 2026-12-19)
- `SKonstruct/lwjgl3` branch `wip/rebase_3.4.3` (same commit as `wip/rebase_3.4.1`, which is kept until deleted): AngelAuraMC's 3.4.1 fork with upstream tag 3.4.3 merged in (a rebase conflicted on commit 1 of 95; the merge had 3 conflicts: `build.xml`, `build-definitions.xml`, miniz, which upstream split into several files, so our Android `ftell`/`fseek` block lives in `miniz_zip.c`). Fork additions stay: the `lwjglx` module, glfw/core patches. Both apps point at it.
- 3.4.3 needs libffi 3.8.0 (new `ffi_call_plan_*` API); `liburing/compat.h` needs its `#ifndef __ANDROID__` closed after the merge; the build needs `JAVA_HOME` = JDK 25 (and `JAVA8_HOME`). The new `lwjgl-mimalloc` module ships on Android; iOS builds with `-Dbinding.mimalloc=false` (it downloads a prebuilt macOS library).
- iOS script specifics: libffi 3.8.0's generator also configures simulator targets, so `ci_build_ios.bash` keeps only `ios_device_arm64_platform` and touches the unused x86_64 headers; the pinned SHA-256 is the 3.8.0 tarball's.
- `GLFWNativeNSGL` is stubbed in the bootstrap like `GLFWNativeCocoa` (the real class's clinit needs `GLFW.getLibrary()`); without it the game logs "MacContextUpdate install failed" and runs on.
- Verified: Android emulator to character select, iOS simulator to the title screen, no crash. Not run in a world or on a device. Upstream is `LWJGL/lwjgl3`; keep AngelAuraMC as the base (we carry its Android/iOS port).

## Silverweave on iOS (as of 2026-12-19)
- iOS reports os.name "Mac OS X", so FlatLaf started its Aqua look and feel (missing in this JRE) and lwjgl3-awt picked its macOS canvas (needs JAWT). Fixes in the shared bootstrap: `readAsLinux` loads FlatLaf's `SystemInfo` with os.name "Linux" and restores it (a global `-Dos.name=Linux` breaks LWJGL's platform choice), and `PlatformMacOSXGLCanvas` shadows the macOS canvas with the same surface as `AndroidGLCanvas`. Verified in the iOS simulator: the editor opens, the model draws, the sidebar works.
- Menus: Swing opens File/Edit/View as their own heavyweight windows (the GL canvas is heavyweight). `restoreWindowsAboveCanvas` keeps their rectangle out of the cleared canvas, and each window that newly appears is validated and repainted once on the EDT; without that its box arrives empty in cacio's buffer. Verified on both apps.
- Layout: the frame's empty title bar is `JFrame` insets (top 35); the overlay crops it and the host makes cacio's screen 35 rows taller (`EDITOR_TITLE_ROWS` / `editorClass` +35), with the pointer mapped back (`awtX`/`awtY`: surface pixels to cacio's screen, plus the title offset). The 3D view stays at full resolution (surface not shrunk) and only the Swing screen is shrunk; skgfx shader effects are forced off in editor mode because the effect chain redirects the framebuffer the canvas viewport is mapped into. Host buttons (keyboard, FPS) sit above the overlay.
- gl4es: the game sets its viewport once, so `gl4es_skgfx_canvas_sync` (called from `glClear`) replays the last raw viewport and scissor when the canvas rectangle arrives or moves. The shim asks `nativeGetSurfaceSize` itself before computing the rectangle: Silverweave never creates a GLFW window, so `width`/`height` otherwise stay 1280x720 until a resize event.
- Simulator: `make sim-build` uses `out/sim/gl4es`, built only when missing, so delete `out/sim/gl4es/libgl4es.dylib` after changing gl4es. In the simulator a tap in the leftmost ~20 pt never reached the game (File is there); taps further in work; not seen on a device.

## Live events request (as of 2026-12-20)
- `/server-list/` answers 200 with body `500` unless the User-Agent is KnightLauncher's Chrome 23 string and `machineId` is a v3 UUID. Ours is random per install (`machine_id` default), not derived from the device (KL hashes firmware ids plus its own random key). Only that request sends the UA. See the Android memory. It also answers `500` to an IP that has not called `GET /status/` first (checked through fresh proxy IPs: list 500 until /status/, then 200, even for a new id; `/player-count/` does not unlock it). KL does this at start, so every fetch greets `/status/` first and ignores the answer. A failed or non-feed answer is logged.

## Stick options and map button (as of 2026-12-23)
- Same rules as Android (its `.claude/memory.md`): `fixedBase`/`aimOnly` in the saved layout and share format, `+addMissingTo:` migration, `btn_map` (GLFW 66), charge pulses in a level. The editor and the right stick dialog were checked in the simulator; in-game behaviour and haptics were not.

## Stale installs (as of 2026-12-23)
- The shared bootstrap's `HeadlessGetdown` overrides stop getdown hanging on the CDN's 403 for dropped versions (see the Android memory). Verified on both apps (iOS in the simulator).

## Launch gating and boot watchdog (as of 2026-12-24)
- `runtimeReady` gates `setButtonsEnabled:`, because a mod sync or reset can end while the runtime is still unpacking. The boot watchdog is paused in the background and restarts while the Steam sign-in is up.

## Sharp HUD and surface size (as of 2026-12-24)
- The safe area can settle after the JVM started (a portrait launch: 2562 px wide, then 2691), and the game is told at once. `viewDidLayoutSubviews` must then rebuild the drawable, or the right edge is cut off and Sharp HUD never finds the HUD start (the rule is in the Android memory).
- Titles use `SKTitleFont` (`utils.m`, Unbounded from the asset catalog's `TitleFont` data set).

## Headless getdown dead ends (as of 2026-12-24)
- `SkBootstrap` runs getdown a second time when the failure says "timed out"; any other failure is final.
- Getdown's proxy paths never call fail or exit, so headless waited out the stall limit. The shared `HeadlessGetdown.detectProxy` never gives up (403, or the 5 s probe missing) and `requestProxyInfo` fails. Offline, an installed game still launches and a fresh one fails with `m.init_error`.
- Offline Steam QR retries wait 2 s times the attempt number (about 30 s in all).

## What mods can read (as of 2026-12-23)
- Code mods run inside the game's JVM: nothing the game holds or can read is safe from a deliberate one; hiding only stops casual reads. The saved web password reaches `SkBootstrap` once through `nativeTakeWebLogin`, never the environment or argv. The Steam token file and its key are still readable.
- Steam: the token is saved as soon as the user approves, `logOnAgain` retries a cut-off logon, and `getAuthSessionTicket` reopens a dropped connection with the stored token (reconnect checked once in the iOS simulator by forcing `client.disconnect()`; not with a real network change).
- iOS: nothing may clear the held login after registering the natives; the game takes it much later.
- If `idb` cannot find its companion, set `IDB_COMPANION=/tmp/idb/<udid>_companion.sock`.

## Skinned bodies, the rest of it (as of 2026-12-25)
- Two gl4es causes, same fix in both apps' `external/gl4es`: `glTexCoordPointer` on unit 1 shared a slot with the game's `boneIndices` (generic 9), and programs with only a vertex shader got a fragment stage that sampled nothing (white, additive). This was also the "white fragments around capes" noted under Graphics baseline work.
- Method: a probe class in the Silverweave editor draws the same numbered knights, and every walkable 6-tile spot of cached areas (no sign-in), on the phone build and on the desktop, and the PNGs are compared. Everything timed must run on the probe's clock, epochs included: models take their epoch from `System.currentTimeMillis()`, so a probe that only fixes "now" scrolls textures by 1.8e8 (noise in the simulator, streaks on the desktop) and gives random poses. Same start and same order on both sides, because the scene and the knights carry state on.
- Result, 1,484 spots in nine areas (scenes 1, 2, 3, 294, 316, 348, 445, 4026, 30896) against the desktop: Android median 0.01% to 0.17% of pixels (294: 1.66%), what is left is swaying flags, spinning crystals and the desktop's own black patches (the Mac GL driver loses a light in 294, 316 and 30896). The iOS simulator is the same apart from the missing large triangles below. 500 random knights on Android: 104 over 1%, the desktop against itself 100; of the 313 that hold still on the desktop 2 differ, by a slight pose offset. 519 of 792 model and particle files drew (the rest are not models), none wrong on the emulator.
- In-game world side by side with the desktop (iOS simulator, compatibility mode off, HIGH, same modpack): Ready Room, Haven, Bazaar, Garrison, Arcade, Town Square, Guild Hall, Training Hall, Hall of Heroes and Lab match. Not checked: a phone's GPU. Android's live world was checked too (see its memory). Shader quality 3 ran in the simulator's live Garrison and Arcade (2 fps on its software renderer, same picture as Android); qualities 1 and 2 were run on Android only.
- The simulator's "Apple Software Renderer" drops large triangles that reach far outside the screen, so light shafts and glows show hard straight edges there. A standalone GL program with the same mesh lost 179 of 518 visible triangles in the simulator and none on the Mac's GPU, so it is not gl4es: do not chase it.
- Emulator: `-gpu host` is much faster than the software GPU. gl4es `LogPrintf` lands in logcat tag `LIBGL`, plain `printf` in `sk-stdout`. After installing an APK, open the launcher and wait for the runtime before starting an activity directly.
- Controls hidden at launch stayed dead when shown because the game binds its controller commands once, early, and only if a pad is present then; the shared `GLFW.java` now always reports one (at rest without a source). SKapsule-NX has its own older copy of the bootstrap and does not have this.
- Checked in Haven in the simulator: hidden start, Go to Haven, eye button, left stick walks.

## GL buffers pile up without the game's own GC (as of 2026-12-25)
- The game calls `System.gc()` and `runFinalization()` on each area change to free the old area's GL objects. Both apps passed KnightLauncher's `-XX:+DisableExplicitGC`, so buffers only went when a full collection happened by chance: 19,000 to 36,000 over a few area changes in the iOS simulator, now level (19,000 in Haven, 6,000 in the Ready Room), pause 0.2 to 0.6 s while loading.
- Likely the cause of Sentry SKAPSULE-A/J ("unable to create native thread" after 18 minutes, with memory free): the simulator's GL driver uses one memory map per buffer, and Android allows 65,530 maps per process. Not proven for phone GPU drivers, and the crash events carry no attachments. May also be issue #45.
- Watch after 2.2.0: if A/J continues, log the line count of `/proc/self/maps` in `mem.log`.
- Shader effects with compatibility mode off, checked the same day: iOS simulator in Haven and the Ready Room (12 fps against 14 to 22), Android emulator at the logon screen. No blobs, no black areas.

## gl4es fixes found by the area comparison (as of 2026-12-25)
- Vertex colours: OpenGL clamps `gl_FrontColor` and the like to 0..1 before the fragment stage, GLES does not. With several lights the alpha passed 1 and the game's `GL_EQUAL 1` alpha test threw every pixel away (the liquid in the glass tubes). `ConvertShader` wraps `main` to clamp them.
- Projected shadows and the blur shader were wrong for the same kind of reason (GL behaviour GLES lacks); the rules are in SKapsule-iOS `docs/ENGINEERING.md`.
- `CACHE_VERSION` (`fpe_cache.c`) must go up whenever generated shaders change, or players keep the old ones from disk.
- `invariant gl_Position` was tried and changed nothing: not needed.
- Draw debugger: build with `GL4ES_DRAW_DEBUG=ON`, set `LIBGL_DRAWDEBUG` to a command file (`drawdebug.c`); in the simulator pass it as `SIMCTL_CHILD_LIBGL_DRAWDEBUG`. Off in normal builds.
- All gl4es build trees of one checkout link to the same `external/gl4es/lib`: never build two at once.
- The emulator's graphics can hang after a few forced stops (black window, no output): restart the emulator, it is not the app.

## Pictures (as of 2026-12-27)
- `docs/images/` holds the launcher pictures: `home`, `home-landscape` (README), `mods`, `server`, `controls-r` (the landscape editor turned 90 degrees clockwise) and `lang-<code>` (the sidebar in the 13 languages). The website copies all but `home-landscape` at deploy time (`scripts/fetch_images.py` there): retake them here when a screen changes, and keep the names.
- Taken on the iPhone 18 Pro Max simulator from a scratch copy of `build/sim/SKapsule.app`: copy the `.lproj` folders in, set `UIStatusBarHidden`, blank the version in the title, sign ad hoc, and start each language with `-AppleLanguages "(de)"`. The simulator sometimes draws the Dynamic Island into a screenshot: take another. Mods needs GitHub's anonymous API limit (60 an hour) to be free.
