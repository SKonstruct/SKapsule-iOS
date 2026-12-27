# SKapsule-iOS Engineering Notes

Invariants, open gaps and diagnostics for contributors. [README.md](../README.md) has the
end-user setup; [CLAUDE.md](../CLAUDE.md) the conventions.

Resolved sagas are condensed to their conclusions. Full detail is in git history.

---

## Current State

The app boots the bundled JRE 25, runs the real Spiral Knights desktop client through
gl4es, plays audio and logs in (Web, or Steam by QR code or username and password). The runtime is the
AngelAuraMC JDK-25 **JIT** build, so on-device runs need JIT: built-in (StikJIT) or the
StikDebug app, both running `skapsule-jit.js` passed inline.

---

## Invariants

Each of these cost at least one debugging round. Breaking one reintroduces a crash that
looks like something else entirely.

### GL threading — `Natives/GameViewController.m`

- **GL may only be issued from the main thread before SK's render thread starts**
  (`self.jvmKicked`). SK's render thread holds `gEAGLContext` (`glfw_ios.m`); two threads
  issuing into one EAGLContext corrupts the Apple driver's own heap. The drawable is built
  once in `viewDidLoad` and never resized afterwards.
- **`[EAGLContext setCurrentContext:nil]` on every exit** from a main-thread GL block, so
  nothing later inherits the renderer's context.
- **Never query GL for the drawable size.** `pointToPixelScale` reads
  `self.lastDrawableSize`; `nativeGetSurfaceSize` reads the cached ints published by
  `sk_gl_set_drawable_size`. Its only caller is `glfwCreateWindow`, which LWJGL runs *before*
  `glfwMakeContextCurrent`: a GL query there is a silent no-op and SK gets the full unscaled
  size (viewport stuck in the bottom-left corner).
- **No GL while the scene is inactive.** iOS terminates an app that submits GL in the
  background. `SceneDelegate` raises `sk_gl_set_paused`; `nativeSwapBuffers` runs `glFinish`
  and parks the render thread on a condition variable until the scene is active again.

### Surface geometry — `Natives/GameViewController.m`

- **`UIView.contentScaleFactor`, never `layer.contentsScale`.** UIKit re-applies
  `contentScaleFactor` to the layer whenever the view joins a window or lays out, so a
  render scale written straight to `gEAGLLayer` is silently reset. Re-assert it on every layout.
- **Render scale must be applied before the first `renderbufferStorage`**, or the HUD is
  laid out for a framebuffer that no longer exists. It is a framebuffer divisor (matching
  Android's `SurfaceHolder.setFixedSize`), not a DPI or Cacio change;
  `-Dcacio.managed.screensize` stays at the **unscaled** screen size. The floor is 0.6: at 0.5
  a 1080p-tall device gives SK a 540 px surface and its UI stops laying out.
- **Safe area is hand-rolled in `gameSafeAreaInsets`**, not `view.safeAreaInsets`. UIKit
  mirrors the sensor-housing inset onto *both* sides, adds ~11pt of margin beyond the
  housing, and reserves the whole home-indicator strip. We inset the housing edge only
  (minus that margin), 8pt on the side edges and 2pt on the long edges.
- `UIInterfaceOrientationLandscapeRight` means the sensor housing is on the **left**.
- **Live drawable resizes go through the render thread.** The resolution slider sets
  `contentScaleFactor` on the main thread and raises a flag; `nativeSwapBuffers` performs the
  `renderbufferStorage:fromDrawable:` at end-of-frame on the thread that owns the context,
  then pushes `sk_input_push_framebuffer_size` so SK re-lays out its HUD. That event is pushed
  **only** for a deliberate resize: it makes the Three Rings renderer rebuild render targets,
  which is not something to do at launch or per slider tick.
- **The drawable follows every later size change.** The safe area can settle after the JVM
  started (a portrait launch), and the game is told the new size at once. `viewDidLayoutSubviews`
  rebuilds the drawable then, or the game's right edge is cut off and Sharp HUD never finds
  where the HUD starts.

### JRE layout — `Makefile` (`METHOD_STAGE_JRE`)

The stock JDK layout, **with no symlinks**: `java.home` is `jre25`, so `jre25/lib/modules`
and the natives (`libjava`, `libjimage`, `libzip`, …) live in `jre25/lib`, `conf/` in
`jre25/conf`, fonts in `jre25/lib/fonts`, and `libjvm`/`libjsig` in `jre25/lib/server`.

- Trust the binary, not upstream source: a layout derived from `openjdk/mobile`'s
  `os_bsd.cpp` (java.home = libjvm's own directory) fails with `Failed setting boot class
  path.` because this VM looks for `<java.home>/lib/modules`. `-Dsun.boot.library.path` and
  `-Djava.home` are not the answer either.
- Signing services rewrite every symlink in a bundle as a small text file, and `make package`
  fails on any symlink.
- **Re-check without a device:** retag the JRE's dylibs with `vtool -set-build-version macos
  14.0 14.0 -replace`, re-sign ad hoc, and call `JLI_Launch` from a small C host (dlopen
  `libjli`, set `JAVA_HOME` and `INTERNAL_JLI_PATH`, forward the `main()` re-entry) with
  `-Xint -XX:-UseCompressedClassPointers -XX:+UnlockExperimentalVMOptions
  -XX:+DisablePrimordialThreadGuardPages -Xshare:off -XshowSettings:properties -version`.
  Boot-path setup runs before the code cache, so no JIT is needed.
- A VM that dies during init prints its reason to stderr and `_exit`s, so the line can be lost
  to the stdio pipe, and `vmout-*.log` (`-XX:+LogVMOutput`) opens *after* `java.home` and the
  boot path are set, so it **cannot** capture this class of failure. Every launch logs the
  size of `lib/modules`, `libjimage` and `libjvm` as installed, and `Build:` (an Info.plist
  stamp, because `CONFIG_COMMIT` goes stale).

### Runtime staging and boot — `Natives/SKInstaller.m`

- **Staged jars refresh on every launch**, comparing each bundled jar with its staged copy
  (size + mtime). Gating it on the version marker served the previous build's frenchpress
  and cacio after an update built from the same commit.
- **`repairGameJars` checks `sk/code/projectx-config.jar` for a canary entry** before each
  launch and drops jar and `.jarv` marker if unreadable: getdown decides validity from the
  marker alone and never re-hashes. Both ports pass `-Dcheck_unpacked=true`.
- **The boot overlay is dismissed only by SK's first frame.** A stall timer (90 s, restarted
  by every status message) replaces it with an error and reports `boot_timeout`; without it a
  client that died during boot left the last getdown status on screen.

### Mods — `Natives/SKModManager.m`, `Natives/SKZipUtils.m`

- **Mod archives and `mod.json` are third-party input.** Zip offsets are bounds-checked,
  declared sizes capped (512 MB per entry, 2 GB per archive), entry names and locale bundle
  keys confined to their extraction root, and every `mod.json` value type-checked.
- **Downloads are verified against the listing's git blob SHA** (and only taken from
  `raw.githubusercontent.com` over HTTPS) before being moved into place. The listing's
  `main` branch is trusted, not pinned. A sync only deletes files an earlier sync wrote
  (`mod_sync_files`); the user's own mods are never removed.
- **The Mods page and apply order** (`Natives/SKModsState`, `SKModsScan`, `SKModsImport`, `SKModsList` `.{h,m}`, Foundation only,
  host-tested by `SKModsTests.m`; UI in `SKModsViewController`). State is `.skapsule-mods.json` in the mods folder (same JSON
  as SKradle's `.skradle-mods.json` and Android's `ModsState.kt`; shared fixtures in `Tests/fixtures/`). A mod is on unless
  listed under `disabled`; a damaged file is an error, never "everything on". Presets: the built-in "SirDank's Modpack" is the
  files the last sync wrote (`mod_sync_files`, never stored), activating a preset turns every other mod off, "current" is
  computed, presets keep no order. Apply takes the enabled mods only (`.zip`, `.jar`, `.modpack`): the saved order when
  **Automatic order** is off, else `SKModOrder` (the mods that write the most files first, equal ones by name, so a small
  mod wins; SKradle's "optimal" order and Android's `ModsOrder.kt`). A mod's weight is the files it writes: no directories,
  `mod.json`/`mod.png`, protected files or paths that leave the root; a modpack sums its top-level inner `.zip` mods. The mods
  fingerprint is the enabled files plus the saved order, so a switch or a move re-applies. Adding a file copies it to a hidden
  name, rescans it and links it into place without overwriting (` (2)` on a clash). Keep these rules in step with Android.
- **Mods apply by themselves** (`Natives/SKModSync.h` decides, `SKModManager pendingSyncAction`, run by the launcher on
  appearing, on becoming active and after a download; same rule and cases as Android's `ModsSync.kt`). Two
  fingerprints are saved after each apply or reset: the mods folder (name, size, time) and the SHA-1 of the
  game's `digest2.txt` (changes when the game updates and puts its jars back). Either differing means apply;
  no mods left but some applied means restore once. The code jars are deliberately not fingerprinted: a private-server
  choice rewrites `config.jar` after each apply. Reset Game Files saves the current fingerprints, so the folder stays
  unapplied until it changes. A failed state is reported once per fingerprint.
- **The game's cursor is the game's own art.** SK makes its cursor as a window cursor: `glfwCreateCursor` (RGBA pixels,
  hotspot) and `glfwSetCursor`. The bootstrap's `GLFW.java` shim keeps each image and passes the selected one to native
  (`nativeSetCursor`, registered like the other GLFW natives; no art = nothing drawn). `glfw_ios.m` turns it into a
  `UIImage` and posts `SKGameCursorDidChange`; `GameViewController` draws it, game pixels scaled to points like the
  game's UI, hotspot on the point `pushCursorAtPoint:` last pushed (touch, trackpad and mouse all feed that point).
  While it shows, a `UIPointerInteraction` hides the system pointer. Android does the same through
  `NativeBridge.onCursorImage` and `GameActivity`. The setting is off by default (`SKShowMouseCursor`).
- **A typed character is key press, char, key release** (`SKKeyboardBridge.m`, `SKGlfwKeys.h`). The game's char
  callback only calls `keyPressed(char, keyCode -1)`, and the game releases only real key codes, so a character alone
  is a press that never ends: the text shows but live searches and form checks wait for the next real key
  transition (Enter, Backspace). A desktop keyboard sends the key press, the char, then the key release; the bridge
  does too, with the US-layout key for the character (text with no key, such as accents and emoji, goes as the
  char only). Same rule and cases as Android's `GlfwKeys.kt`.
- **Apply fails closed:** if a jar cannot be rebuilt or swapped, the code jars stay as the
  restored originals and the user gets the error. Apply and remove run under a background
  task (about 30 s of grace if the app is backgrounded).
- A missing digest ("No digest for…", error code 8 in `SKModManagerDomain`) means the game
  was never launched; it is shown to the user, not reported.

### Crash reporting and news — `Natives/SKReporter.m`, `Natives/SKNewsFeed.m`

- **No Sentry SDK.** Its crash handler installs Mach exception and signal handlers that
  HotSpot needs for implicit null checks, and it declines to report under a debugger, which
  every JIT run has. `SKReporter` POSTs an envelope itself; the real signal is the JVM's
  `hs_err`, sent on the next launch with a scrubbed log tail.
- **Report only failures, not user-fixable states** (JIT wait cancelled, game not yet
  launched). They are shown as alerts.
- **The news service is plain HTTP**, so its payload is untrusted: image and link URLs are
  dropped unless HTTPS, the body and the decoded image are size-capped, a response is cached
  only if it parses, and `machineId` is a constant, not a device identifier. `/server-list/` answers `500` (HTTP 200) unless the User-Agent is KnightLauncher's and the id is a v3 UUID; the id (`machine_id` in NSUserDefaults) is random, made once per install, not derived from the device; only that request sends the UA. It also answers `500` to an address that has not called `GET /status/` first (as KnightLauncher does at start), so every fetch calls `/status/` first and ignores the answer; a refused or non-feed answer is logged as `[SKNewsFeed]`. ATS allows
  cleartext for `flamingo.knightlauncher.com` only.
- **The news card's picture is one layer behind the pages** (`SKNewsArt.m`); the pages carry only text. During a change
  the Metal layer draws both, the text from textures of the two pages, with SKradle's wave (`eventart.frag`). It follows
  the strip's offset and nothing else, so the timer and a finger play the same change. The shader is Metal source compiled
  at run time, so neither build needs a `.metal` step; Android's copy is in `NewsArtView.kt`, change both. The layer runs
  only during a wave and presents with the transaction, or the card flashes when it trades places with the views.
  `SKNewsMotion.h` picks the motion: Low Power Mode keeps the plain slide, Reduce Motion changes at once.
- **The strip is laid out left to right in every language**, because offsets, dots, links and the wave count pages
  from the left.

### Built-in JIT — `Natives/SKBuiltinJIT.m`, `Natives/JITHelper/`

A process cannot debug itself, so the `SKJITHelper.appex` extension links StikJIT and
attaches to the app's pid over the device's debug tunnel (a loopback VPN + a pairing file),
running `skapsule-jit.js` passed inline. The app starts it through the private
`NSExtension` API (`com.apple.ar.viewer` extension point, the same route pziOS uses). Its
debugger attaches like StikDebug's, so readiness is still `isJITEnabled()`. The StikDebug
path passes the script inline too (`script-data`, base64url).

- Built twice, kept in step: `METHOD_STAGE_JITHELPER` (plain `swiftc`) for `make
  package`, the `SKJITHelper` target in `project.yml` for Xcode.
- `StikJIT.framework` sits in the **app's** `Frameworks/`, not the extension's: `ldid`
  cannot sign a framework nested in an extension in an app. Only the extension links it, so
  the app never loads it below iOS 17.4.
- StikJIT's `project.yml` declares no `Info.plist`; `build-stikjit-ios.sh` writes one,
  because installd rejects a framework without it.
- `xcode-payload` must not empty `Frameworks/`: Xcode has embedded StikJIT there by then.
- `codesign --verify` cannot check this bundle (macOS reports `ldid`'s iOS signatures as
  "not signed at all"); re-signing with zsign is the check that means something.
- CI needs `xcodegen` to build StikJIT.
- **StikJIT is built from a patched copy** (`scripts/patches/stikjit-high-address.patch`, from
  a community fix; the submodule stays at the upstream commit). Upstream writes page addresses
  as nine hex digits, which truncates any JIT mapping above 0xfffffffff (reported on iPads).
- **On iOS 26+ the helper reads the device's RemotePairing port** from its `_remotepairing._tcp`
  Bonjour service (`RSDPortResolver.swift`): the device picks the port at boot, so StikJIT's
  fixed 49152 can be closed. Needs `NSBonjourServices` in the helper and the app's Info.plist
  plus the Local Network permission.
- **Before a request, the route to 10.7.0.1 must leave by a VPN interface** (an unsent UDP
  connect, `SKBuiltinJIT.m`); otherwise the helper can only time out. When it does not, the app
  opens the loopback VPN app (`SKBuiltinJIT.loopbackVPN`), waits for the user to leave and return, polls up to
  10 s for the tunnel to route, then continues; 2 minutes without a return gives up. Failures get advice from
  `SKJITAdvice.h` (pairing replaced, another VPN or profile, VPN off, cellular-only), covered by
  `make test`. Cellular data alone breaks the loopback.
- **Two loopback VPN apps**: LocalDevVPN when installed (`localdevvpn://enable?scheme=skapsule`, returns by itself), else
  Clash Mi (`clashmi://connect`, no way back). LocalDevVPN left the App Store in 2026-12, so new users only get Clash Mi.
  Clash Mi needs a profile with `tun.loopback-address: 10.7.0.1`: ours is `skapsule/loopback.yaml` in the website repo,
  added with `clashmi://install-config`. **That URL is compiled into the app: never move or remove the file.** The app cannot
  see whether Clash Mi kept or chose the profile, and a wrong one passes the route check, hence the advice texts. Not
  yet run on a device with the helper.
- **On-device pairing (iOS 27+)** (`SKJITPairing.m`, `Natives/RPPairing`, C interface
  `SKRPPairing.h`): iOS 27 lists `_remotepairing-pairable-host._tcp` services under Developer Mode
  and asks for a PIN the "computer" shows. The Rust library (idevice's `PairableHost`) listens
  and runs the pairing; the app publishes the Bonjour service through `dns_sd` (Local Network
  permission only), shows the PIN (alert, notification, continued-task subtitle) and saves the
  pairing file through `SKBuiltinJIT savePairingData:`. The user is in Settings meanwhile, so a
  `BGContinuedProcessingTask` (`<bundle id>.pairing.*` in `BGTaskSchedulerPermittedIdentifiers`;
  the Makefile rewrites the prefix) keeps the app alive; a sideloader that renames the bundle
  leaves the plist stale and iOS refuses it, leaving the ~30 s grace period. Every pairing makes a
  new key under the same identifier, so only the newest pairing file works. A pairing stops after
  5 minutes. Notices of the Rust crates ship as `legal/LICENSES-rppairing-crates.txt`.
- **JIT Setup is a bottom sheet** (`SKJITSetupViewController`): a navigation controller in a
  medium/large sheet. The root lists the ways; each pushes a page (pair, import, loopback VPN, enable,
  StikDebug, TrollStore, jailbreak). Pages rebuild from state on every change (pairing notifications,
  a 1 s `isJITEnabled` poll), so there is no per-view bookkeeping. TrollStore and jailbreak exist only
  where `canGrantOwnJIT` (before iOS 26): from the TXM on, a debugger must stay and answer the VM.
  TrollStore asks `apple-magnifier://enable-jit`; a jailbreak is detected by `/var/jb` and by the
  process already being debugged at launch (`noteLaunchState`, read in `main` before anything attaches).
- **The pairing continued task must be registered for the concrete identifier it submits**
  (`<bundle id>.pairing.session`; `.pairing.*` is only what Info.plist permits): submitting an
  identifier nothing registered raises, which crashed the first on-device pairing. The task also has
  to report progress or iOS ends it.
- **Method is Automatic by default** (StikDebug app if installed, else built-in), never switched
  after a failure.
- **StikJIT is pinned at upstream 2.0 (`a9ccad9`)**, which has its own `_remotepairing._tcp` port discovery
  (`automaticallyDiscoverRSDPort`, on only when the port is the default 49152). Ours (`RSDPortResolver.swift`) still
  passes the port it found, so upstream's never runs; keep it unless upstream's proves better on a device. Its
  script rule is unchanged: on a TXM device our inline script runs, without one it attaches only. The patch applied
  cleanly and the framework and helper build; none of it has run on a device.
- None of the patch, port lookup, advice or on-device pairing has run on a device yet.

**The JIT badge has one blind spot.** `isJITEnabled` on a TXM device checks `CS_DEBUGGED`
plus `getppid() != 1` (`utils.m`): it sees that *a* debugger is attached, not that it runs
`skapsule-jit.js`. A debugger without the script (an old StikDebug ignoring the inline
script) turns the pill green and the launch proceeds into `brk #0x69` with nobody to service
it: the process dies instantly, with no `hs_err`, a 0-byte vmlog, and a log that stops after
`[JIT26] Requesting N MB for JIT mapping`. There is no reliable in-process check, so the gate
is unchanged. `skInstallJITTrapGuard` (a SIGTRAP handler for the exact `brk #0x69` word, which a
servicing debugger never lets reach it) holds the VM's thread and repeats the instruction every
second, while the game screen says why; once a debugger with the script attaches, the boot goes on.
Never skip the instruction: with x0 = 0 HotSpot falls back to a plain `mmap`, which succeeds but is
not executable, so the first stub is a SIGBUS in `call_stub` (Sentry SKAPSULE-IOS-3). Checked on
macOS with lldb answering a later repeat; not yet on a device. A run that died without the guard's
log line (`SKPreviousRunDiedOnJITTrap`: the request line without `[JIT26] mapping at RW=…, RX=…`)
gets an alert at the next launch.

`assets/skapsule-jit.js` sets `detachAfterFirstBr = true`, so the script services exactly one
trap. A second executable reservation later in a session would hit the same dead trap;
that is why the code cache must stay large enough (`-XX:ReservedCodeCacheSize`) that HotSpot
never needs one.

### Graphics pass — `external/skgfx/mobile/skgfx.c`

The FPS counter, sharpening (CAS) and Sharp HUD, ported from KnightLauncherPlus's `skgfx`. **`skgfx.c` and
`skgfx.h` come from the `external/skgfx` submodule (single source: SKonstruct/skgfx, MPL-2.0), shared with SKapsule
(Android):** change them in that repo and bump the pointer here. `Natives/CMakeLists.txt` and `project.yml` (then
`xcodegen generate`) point at `external/skgfx/mobile`. The decisions and
settings are in `SKGfxSettings.h` (Android: `GfxSettings.kt`), tested by `make test`.

- **Redirect:** gl4es maps the game's framebuffer 0 to `glstate->fbo.mainfbo_fbo`. The gl4es fork exports
  `gl4es_skgfx_set_main_framebuffer()` and a hook table (`gl4es_skgfx_hooks`: ortho, draw, viewport,
  scissor, blendfunc), all NULL unless set. The game draws into our scene target; `skgfx_present(gFramebuffer, …)`
  puts it on the window (CAS when asked) just before `presentRenderbuffer`. These patches are ours only: do not
  offer them upstream. **A device's `out/gl4es` must be rebuilt (`scripts/build-gl4es-ios.sh`) to carry them:**
  with the old library the pass logs "no graphics hooks" and stays off. The dylib exports only `gl4es_`-prefixed
  entry points, so the module looks those up first.
- **Offscreen path** is on when sharpening > 0 or (Sharp HUD and scale < 1); otherwise the layer is
  `contentsScale`-scaled as before. On it the layer stays native-sized and the pass scales.
- **What the game believes its size is** (`skgfx_believed_size`; `SKGfxGameSize`, which also scales touches): the
  scene size, or with Sharp HUD the full drawable (the game lays out and rasterises text at full size; its viewport
  and scissor are scaled down for the scene). Changes reach the game as a framebuffer-size event
  (`push_size_if_changed` in `glfw_ios.m`), so they apply live.
- **GL discipline:** anything gl4es tracks changes through its own entry points; everything else is saved and
  restored exactly. `apply_pending_resize` rebinds framebuffers behind gl4es's back, so `skgfx_after_swap`
  re-asserts the game's framebuffer every frame. No GL text: the counter is a `UIView`. Fails open.
- **Sharp HUD start** is the first full-window `glOrtho` after 20 depth-tested draws (as KLP). Not supported: MSAA on
  the layer, a game screenshot taken while the HUD is drawn.
- **Verified** (iOS 27.0 simulator, login screen): counter shows and hides; sharpening engages with the scene at
  60% inside the native drawable; Sharp HUD starts after 25 draws with a crisp, smaller HUD over a soft scene;
  leaving and re-entering the app keeps all of it. **Sim-only / not measured:** real-device fps and GPU time
  (`SKGFX_TIME=1` in the environment logs the pass's GPU ms every 120 frames; the simulator's ~4 fps says nothing),
  thermals, in-world Sharp HUD (needs a login), a device run at all. The simulator's login scene shows opaque
  black shards with or without this pass (same with the pre-merge gl4es), so that is the simulator, not a regression.

#### Shader effects (`skgfx_set_fx`, "Shader effects" switch in the settings dialog, experimental, off by default)

Quality 0 (Low): ambient occlusion (6 samples, half size, a third from 1000 lines up, depth-aware 5-tap blur), a quarter-size bloom and a grade, all in `skgfx.c`
(GLSL ES 1.00). Needs ES 3 or `OES_depth_texture` + `OES_packed_depth_stencil`; otherwise it logs "shader effects off"
and the scene is untouched. The `FX_*` look constants equal the desktop schema defaults (`SkGfxMobileDefaultsTest`). Qualities 1 to 3
(`skgfx_set_fx_quality`, "Shader quality", `gfx_fx_quality`) run their own chain (`FX2_*`, GLSL ES 3.00) and fall back to Low where ES 3 or a shader is missing: occlusion, a shadow march
towards the area's main light and lamp light in one pass, plus bounced light (High) and floor reflections (Ultra).

- **Where the light comes from:** `world_draw` reads lights, model view and the depth write mask from gl4es' own getters at each
  draw before the HUD start. Everything is screen-space: there are no shadow maps, so the cost does not grow with the scene.
- **See-through things are not shaded (High and Ultra):** `keep_solid` copies the scene at the first draw without depth writes, once 80% of the
  last frame's solid draws are done. Smoke and glows are added back over the lighting.
- **Added light needs headroom:** it fades on bright paint, or snow turns flat white.

- **Size contract:** `hud_effective` and `skgfx_believed_size` depend only on Resolution and Sharp HUD. Effects never
  force a HUD layer; without one they run at the HUD start and the result is drawn into the scene, so the HUD lands on
  top of the graded picture. Do not let the switch change the size the game is told.
- **Never feed the graded picture back.** The game does not redraw every pixel each frame (loading screens, areas it
  leaves alone), so the scene's colour is the next frame's starting point. Writing the grade back used to compound it
  frame after frame into black and saturated red/green/blue blobs. `fx_in_scene` puts the graded texture in the
  scene framebuffer's place for the HUD (`fx_swapped`), and `fx_unswap` puts the untouched raw scene back after
  presenting. Keep that pairing.
- **Depth texture format:** on ES 3 the packed depth-stencil texture must use the sized `GL_DEPTH24_STENCIL8`
  (`g.fx_es3`); the unsized `GL_DEPTH_STENCIL_OES` is only valid on the ES 2 extension path. The wrong one gives
  FBO status `0x8cd6` and effects silently off, which an emulator may not show.
- **Verified** (iOS 27.0 simulator, Wasteworks depth 1, stable over 40 s; Android emulator, Arcade solo through the
  Clockworks): chain runs, no blobs, no black. **Not measured:** GPU cost on a device (`SKGFX_TIME=1`), thermals.
- **Simulator:** the app reads its preferences from its container plist. Terminate it, `plutil -replace
  gfx_shader_effects -bool YES <container>/Library/Preferences/com.skonstruct.skapsule.plist` (container from `xcrun
  simctl get_app_container booted com.skonstruct.skapsule data`), then `make sim-run`; `simctl spawn defaults` does not
  reach it. To find which stage misbehaves, temporarily return one stage texture (scene, AO, bloom) from `run_fx` and
  read the screenshot. `sim-run` resumes the account's last expedition, so quit the Android game first.

### JVM flags — `Natives/JavaLauncher.m`

Checked against KnightLauncher's "Load recommended settings" (G1, `-XX:+DisableExplicitGC`, 2048 MB on a desktop).

- **Never pass `-XX:+DisableExplicitGC`** (either app): the game calls `System.gc()` and `runFinalization()` on each area
  change, and that is what frees the old area's GL buffers. With the flag, they grew by about 15,000 per Haven visit;
  without it Haven holds 19,000 and the Ready Room 6,000 on every pass, for a 0.2 to 0.6 s pause inside the loading screen.
- **SerialGC, not G1:** G1 crashed this JRE entering Haven (SIGSEGV in `G1CodeRootSetHashTable::bulk_remove`, only
  reachable under G1). Android's JVM picks G1 by ergonomics; about 100 forced collections there, each after dropping 40
  compiled classes, did not reproduce it.
- `-XX:SoftRefLRUPolicyMSPerMB=10` matches KnightLauncher. The heap cap defaults to **1024 MB** (`SK_RAM_DEFAULT_MB`),
  with `-Xms128M`: it is a ceiling, not a commitment.

### gl4es

- **Generic attributes have their own storage** (`ATT_GENERIC`, `VAO_VATTRIB`, `program_t.va_slot`), apart from the
  built-in arrays, as desktop GL does; only generic 0 is the vertex array. Sharing them let `glTexCoordPointer` on unit 1
  overwrite `boneIndices` (generic 9), and skinned bodies with a second texture unit fell apart.
- **A program with only a vertex shader gets its fragment stage from the live fixed-function state**
  (`default_fragment`, `fpe_ReleventState_DefaultFragment`). The one made at link time samples no texture: the game's
  reflection pass (`skin.vert` alone, additive) painted bodies white.
- **Colours are clamped where OpenGL clamps them**: the colours a vertex shader writes (`ConvertShader`) and the alpha before the
  alpha test. GLES does neither: with several lights the alpha passed 1 and failed the game's `GL_EQUAL 1` test, so whole objects vanished.
- **Projected textures (shadows, light shapes)**: eye planes are transformed by the inverse modelview at `glTexGen` time, a generated
  Q always divides, and `GL_CLAMP_TO_BORDER` is mixed in by the shader (`_gl4es_TexBorder_N`), since GLES may lack it.
- **Derivative stand-ins keep their own names** (`_gl4es_dFdx`): a compiler that knows the built-ins refuses a redefinition.
- **Bump `CACHE_VERSION` (`fpe_cache.c`) with every change to generated shaders**, or players keep the old ones from disk.
- **Every gl4es build tree links to one `external/gl4es/lib/libGL.*`**: never run two builds of a checkout at once.

- **`gl4es_glDetachShader`'s `if(glprogram->linked) return;` early-out is load-bearing**
  despite being spec-incorrect. gl4es keeps raw `shader_t*` in `last_vert`/`last_frag` and
  never clears them, so a real detach frees a shader the program still reads. Fix
  `last_vert`/`last_frag` and `glprogram->attach[]` first if this is ever revisited.
- **`kh_foreach`'s second parameter is the key, not the bucket index.** Never pass it to
  `kh_del`. Using it that way (`clear_program`, fixed) freed each `uniform_t` while its
  bucket stayed live, and `fill_program`'s sampler-init loop then wrote through freed memory:
  the arbitrary-offset heap write behind every libmalloc "corruption of free block" abort.
  It hid for so long because upstream never *read* the stale pointer; a leak fix that did
  gave AddressSanitizer something to catch.
- **Do not use `malloc_zone_check` on iOS 27**: the xzone allocator makes it blind.
- **ES3 core capabilities** (`npot`, `elementuint`, `depthtex`, `rgtex`) are forced on ES3
  contexts alongside the renderbuffer formats. They change codegen and sampling paths, so
  bisect here first if new visual artifacts appear; `LIBGL_NOES3CORE=1` disables the block.
  `GetHardwareExtensions()` matched ES2-era `OES` names, but on ES3 `packed_depth_stencil`,
  `depth24` and `rgb8_rgba8` are core and never advertised, which split
  `GL_DEPTH24_STENCIL8` (rejected by Apple GPUs); they are now probed from `GL_VERSION`.

---

## Diagnostics

### GL trace (`LIBGL_TRACE`)

gl4es logs, once per call site and again at 10, 100, 1000 repeats: GL errors (its own and the driver's) with the gl4es function and line,
shader compile and program link failures with their source and log, incomplete framebuffers, stubbed functions, depth and float textures,
and shadow compare modes. Each line starts `TRACE`; the first is `TRACE on`. A driver error left by an earlier unchecked call is
blamed on the next checked one, so read a site as "at or just before". Simulator: `SIMCTL_CHILD_LIBGL_TRACE=1 make sim-run`, the lines land in
`latestlog.txt`. `out/sim/gl4es` is only rebuilt when missing: delete it after changing gl4es. Same switch and code in SKapsule (Android).

### Draw debugger (`LIBGL_DRAWDEBUG`)

Only in a gl4es built with `GL4ES_DRAW_DEBUG=ON ./scripts/build-gl4es-ios.sh`. The variable names a file that is read while the game runs:
`list` shows each combination of program, state and textures, `dump ID` prints a draw's shaders, attributes, uniforms and texels, and
`hide`, `nocull`, `nodepth` and `split` change it (`external/gl4es/src/gl/drawdebug.c`). Output lines start with `DRAWDBG`.

### AddressSanitizer

```sh
SK_ASAN=1 ./scripts/build-gl4es-ios.sh    # + uncomment OTHER_LDFLAGS in project.yml
```

`scripts/stage-app-assets.sh` copies the runtime into `Frameworks/` when gl4es carries the
dependency. Reports reach `latestlog.txt` via the stdio tee. Three prerequisites:

- **The app must link the runtime**, not the dlopen'd gl4es: arriving late aborts with
  *"Interceptors are not working"*. `project.yml` links it into `SKapsule.debug.dylib`,
  which dyld loads before `main()`. Linker flag only; app code stays uninstrumented.
- **Nothing may call `malloc_zone_check`**: ASan leaves that zone callback unimplemented
  and aborts with *"CHECK failed: sanitizer_malloc_mac.inc"*.
- Options come from `__asan_default_options()` in `Natives/main.m`, since `ASAN_OPTIONS`
  cannot be set for a sideloaded app. Signal handling is left to the JVM.

Expect ~2-3x slower. Diagnostic only.

### Java preferences

Prepared before each start by `SKGamePrefs.h`, matching Android's `PrefsInstaller`: a fresh install gets
`anonymous_logon=false`, `auto_target=false`, `compatibility_mode=false`, `cull_transients_prod=true`,
`render_effects=true`, `render_quality=LOW`. An existing file keeps the player's choices, the quality included, except that
`compatibility_mode` and `render_effects` are set once (the marker `.skapsule-graphics-set`, one folder above it): every
install up to 2.1.3 started in compatibility mode. `auto_target` and `cull_transients_prod` are added wherever they are missing.

The file lands at `.userPrefs/.java/.userPrefs/projectx/prefs.xml` under the private home (the JDK's
`FileSystemPreferences` appends `.java/.userPrefs` itself).

The private home is `Library/SKapsule/home` (`SKAPSULE_USER_HOME`, set by `init_setupPrivateHome`), not `Documents/`:
it holds `steam.creds` and the AES key that seals it (`co/frenchpress/prefs.xml` in the same prefs tree), and
`Documents/` is shared through Files and Finder. A `Documents/home` from an older build is moved over once at launch;
if the move fails the app starts with an empty home (a new sign-in), logged as `[Pre-Init] Could not move home/`.
Sign out goes through `+[SKInstaller clearSteamLogin]`, which removes the token, its `.tmp` and the key.

### Simulator

`make sim-run` builds, installs and runs the app in the iOS Simulator with no device, signing
profile or JIT helper (`scripts/sim/`, after Wintur's `docs/SIM-LOOP.md`). It uses its own `build/sim`
and `out/sim`; no device target is involved.

- **`build-libs.sh`** rebuilds gl4es, openal-soft and the pairing library against the
  iphonesimulator SDK with the device scripts themselves (`SDKPATH`, `OUT_DIR`, `RP_TARGET`
  overrides) into `out/sim`.
- **`build.sh`** compiles the app with CMake for the simulator, stages the JRE from the assets zip into
  `out/sim/jre25` with the same layout and trimming as `METHOD_STAGE_JRE` (**keep the two in step**),
  and stages the device build's jars. The JRE and the LWJGL natives are the device builds with only
  their Mach-O platform retagged (`vtool -set-build-version iossim`): the arm64 code is the same and
  dyld in a simulator refuses an iOS-platform image. Everything is signed ad hoc, with no entitlements;
  there is no `SKJITHelper.appex` and no StikJIT. It puts `Natives/config.h` back afterwards (CMake
  writes it into the source tree, where Xcode also reads it).
- **`run.sh`** boots `SK_SIM_DEVICE` (default iPhone 18 Pro Max), installs over the existing app (the
  downloaded game survives; `--fresh` forgets it), launches, taps Launch with idb (`idb_companion`
  required) and waits for `[NativeBridge] renderReady`. `build/sim/runs/<time>/` gets the screenshots
  (`launcher.png`, `game.png`), `latestlog.txt`, `vmlog-*.log`, any `hs_err`/crash report and a summary.
  Exit 0 means: launcher UI up, game rendered, no crash.

**Verified** (iPhone 18 Pro Max, iOS 27.0, from a fresh install): the launcher UI, the JIT JRE booting,
getdown downloading the game, and the logon window rendering through gl4es. The VM creates its mirror-mapped
code cache in-process (`[JIT26] mapping at RW=…, RX=…`) and the code cache fills (3 to 8 MB in use), so
HotSpot compiles: the macOS kernel grants executable memory with no debugger and no `brk #0x69`.

**Sim-only** (what passes only because of an accommodation; `TARGET_OS_SIMULATOR` in `utils.m`, compiled
out of the device build):

- `DeviceGetJITFlags()` is 0, so `DeviceHasTXM()` (which libjvm `dlsym`s) says no TXM and no mirrored
  mapping; `isJITEnabled()` is YES, so the pill is green and a launch never waits for a debugger.
- The JRE and LWJGL natives are retagged device builds, not rebuilt. GL ES is Apple's simulator
  implementation, not the device GPU (`default FBO binding: 1`).
- That implementation drops large triangles that reach far outside the screen: light shafts and glows show hard straight
  edges. A standalone GL program loses the same ones (179 of 518), a real GPU none, so this is not gl4es.
- That implementation draws on one CPU thread, so `applyGfxConfig` caps the game's surface at 600 px high (the game's
  windows need 578) and ignores Resolution without Sharp HUD. Ready Room went from 2 fps to 16 with Sharp HUD at 41%.
  `SIMCTL_CHILD_SK_SIM_FULL_RES=1` keeps the full size.
- `os_proc_available_memory` is 0 in the `[mem]` lines.
- The log shows `MacContextUpdate install failed` (`NoSuchMethodError` on `GLFW.getLibrary`) from the
  game's Mac-only path; not compared with a device log.

The simulator is a testbed for boot, UI, input and layout. It is **not** one for what depends on the
device: the StikJIT attach, `SKJITHelper.appex`, pairing and the loopback VPN, the SIGTRAP guard and the
`brk #0x69` path (TXM), jetsam and memory pressure, thermal throttling, Metal/gl4es performance, or Game
Mode. Call a result "sim-only" when it rests on a simulator accommodation. The repo's `.claude/skills/`
carry the simulator-driving skills (`skapsule-simulator` says how they apply here).

### Footguns

- **An Xcode build stages `out/bootstrap/sk-bootstrap.jar` as it is.** `scripts/build.sh` and CI rebuild it every time, but
  Xcode does not: after a change in `external/bootstrap` (or a JNI method added on both sides), run
  `scripts/build-bootstrap.sh` first. A jar older than the app lacked `nativeCombatState`, and since `RegisterNatives`
  stops at the first method the jar lacks, none of the natives after it (`registerGlfwNatives`: all input) registered.
  `JavaLauncher.m` now registers `nativeCombatState` on its own, so a stale jar costs only the combat signal; the log
  says `nativeCombatState not in sk-bootstrap.jar`. Across app updates `SKInstaller` re-stages on every launch, comparing a jar up to 1 MB by content and a larger one by size and
  date, so an update never keeps an older bootstrap, frenchpress or cacio jar.
- **The `[Pre-Init] Commit:` line goes stale.** `Natives/config.h` is generated by
  `configure_file` but also checked in, and only regenerates when CMake *configures*. Do
  not use it to decide whether a build contains a change; jars and dylibs stage from
  `out/` independently.
- **The deployment target is 17.4 everywhere** (`Makefile`, `project.yml`, the JIT helper):
  the oldest iOS the JIT methods (StikJIT, StikDebug) work on. Raising it drops TrollStore
  installs on iOS 17.0 and older; the TrollStore build is untested either way. Keep the app,
  helper and `apps.json` `minOSVersion` in step.
- **The "SKapsule Heap Diagnostics" scheme does nothing.** Its `MallocScribble` /
  `MallocGuardEdges` only apply when launching from Xcode, and Xcode's debugger cannot
  service the JIT trap.
- **Game Mode not engaging is not proof the keys are wrong.** `LSApplicationCategoryType`
  is what the OS decides from (`LSSupportsGameMode` / `GCSupportsGameMode` only opt in or
  out), and it skips a relaunch that follows too soon after the last quit; allow ~5 minutes
  between test launches. It never engages in the simulator.

---

## Known gaps

- iOS has no hardware-key auto-repeat (UIKit does not repeat `UIPress`; needs a timer keyed
  off `pressesBegan`/`pressesEnded`) and reports no NUM_LOCK bit.
- `glfwGetJoystickHats`/`Name`/`GUID` return null while `glfwJoystickPresent` returns true,
  and only `jid 0` is supported: a second controller is invisible.
- Mouse-button callbacks always report `mods = 0`, so shift/ctrl-click is invisible to SK.
- The input queue drops the *newest* records when full (`glfw_ios.m`), which for keys means
  a lost release and a stuck key. Related: a held button latches if its input source
  disconnects while another source is still active.
- UI: `handleChromeDrag` doesn't clamp, so a gear button dragged off-screen is
  unrecoverable; cancelling the "Waiting for JIT" alert leaves `bootOverlay` with no dismiss
  path.

---

## Touch parity with Android

Ported from `SKapsule/launcher/.../touch/`. **Keep the two in sync**: the layout schema,
default node table and slider ranges are meant to stay comparable, so a change to one
usually belongs in the other.

- `Natives/SKTouchControls.{h,m}`: percent-based node model + `SKTouchLayout`
  (`globalOpacity`, `defaultVersion`, `renderScale`, nodes; `actionBarVisible` and `controlsEnabled` are session-only and never saved),
  JSON-persisted in `NSUserDefaults`. All 16 Android default nodes including `btn_esc`
  (GLFW 256). `scale`/`renderScale` clamp on load so an older schema can't decode to 0.
- `Natives/SKTouchControlOverlay.{h,m}`: edit mode, per-node visible/scale, opacity and
  resolution sliders (each full width, title with its value, reset icon to the default), **Show Controls**, double-tap-confirm Reset in a row with Layouts in the brand colours.
  Every appearance change re-asserts `sk_gamepad_set_virtual_active(controlsEnabled)`, or a
  latched `Strafe` toggle has no reset path. Right stick presses axis 5 and holds the last
  aim direction 200 ms on release. **Deadzone applies to physical sticks only.** Strafe has one owner and is sent as key C only
  (the shared bootstrap binds C when the control scheme has no Strafe key). The button is retired: its default is commented out and saved layouts
  drop it, the latch logic stays. The owner is
  `SKStrafeHolding()`: held, the game keeps the player facing where they are (measured on Android: with it latched the right
  stick no longer turns the player), so it is held only for the Strafe button's latch and for the left stick moving the player
  alone, either with "Auto rotate player" off (the left stick's `holdFacing`, inverted so a layout saved before it keeps it
  on) or after a screen tap has had `kTapSettle` to turn the player; never while the right stick or an unsettled tap aims.
  Mirrors Android's `StrafeInput`/`strafeHeld` (unit-tested there). `SKStrafeReassert()` re-presses a latched Strafe
  after a cursor tap that reaches the game: the game drops it after menu taps (pet or gear changes) while the state we
  report never changed. Unverified in a level.
- `Natives/SKLayoutShare.{h,m}` (Foundation only): the layout **export/import format** and the preset
  store, a port of Android's `touch/TouchLayoutShare.kt` + `TouchLayoutPresets.kt`. An export from either
  app must import on the other, so the two must accept and refuse the same files. The file is
  `{format:"skapsule-controls", version:1 (an integer), name, globalOpacity, actionBarVisible, nodes:[{id,
  xPercent, yPercent, scale, visible}]}` (an older file's `floating` is ignored; `actionBarVisible` is still required and
  written for older apps, but never applied: `actionBarVisible` follows the game). Only the arrangement is shared (not `renderScale` or
  `controlsEnabled`), and a file is untrusted: size capped at 64 KB, at most 64 nodes, finite numbers clamped
  to the editor's own ranges, a repeated known id refused, unknown ids ignored, and any structural error
  refuses the whole file. `-[SKTouchLayout applySharedLayout:]` lays the values over the app's own nodes by id,
  so a file can move controls but never change what they send. `Natives/Tests/SKLayoutShareTests.m`
  (`make test`) and Android's `TouchLayoutShareTest.kt` parse the same two fixtures, one written by each app
  (`Natives/Tests/fixtures/`, copied to Android's `src/test/resources/`); keep them identical.
- **Editor pages and the sticks.** The overlay's tab strip (Edit | Settings; the gear closes the editor, the standalone editor has Done) switches `_page`: Edit shows the selected control's own dialog, docked by
  `SKDockPlacement.h` (the middle of the screen, or the nearest spot to it that clears the selected control, the tab strip and the standalone editor's Done button; same rule
  and cases as Android's `DialogDock.kt`), Settings the full panel with controls shown untouchable. Every stick is
  a floating one: a square zone, not a circle (there is no fixed stick any more): the overlay lays its view out as the zone (1.5 stick
  diameters, capped at 62% of the height and 36% of the width) centred on `xPercent`/`yPercent`, kept on screen, and
  sets `stickRadius` for the stick inside it. The view is hit like any control (buttons are added later, so they win), `hitTest:` returns nil for
  anything else so it reaches the game, `touchesBegan:` puts the base (`_base`) under the thumb clamped inside the
  zone, the base follows a thumb dragged past 0.6 of the stick radius (still inside the zone), and release puts it
  back at the middle. The zone is drawn always (rounded square, hairline edge); the stick only under a held thumb,
  a faint ghost otherwise. The editor drags a zone like any control. Android does the same (`TouchJoystickView`). Touch defaults: opacity 0.6 (half the slider,
  `SKDefaultOpacity`), `actionBarVisible` (combat buttons) not saved: it follows the game, every button (ESC too) at 0.8 of its base size, positions on a grid in
  `defaultLayout` (identical to Android's `createDefaultLayout`). `SKDefaultLayoutVersion` (3) marks the default: `loadLayout` replaces a layout saved with an older `defaultVersion` by the current default once (keeping opacity, render scale and Auto rotate) and saves it; bump it only when the default changes in a way every player should get. Android: `TouchControlManager.resetToCurrentDefault`. The chrome row (gear, Show Controls eye, keyboard) defaults to fixed
  centres on y 0.05 (`kChrome*` in `GameViewController.m`, same as Android's `CHROME_*`; bump the layout version when
  they change), uses the touch buttons' fill and `-[SKTouchControlOverlay effectiveOpacity]`, and drags freely: the
  tap slop applies only until the finger first crosses it (`chromeDragActive`). The FPS pill sits at the top centre.
- **Combat button icons.** `btn_defend/attack/dodge/shieldbash` (and the retired `btn_strafe`) draw a vector glyph (`SKGlyphForNode` in
  `SKTouchControlOverlay.m`; path data is absolute M/L/C/Z on a 24-unit grid, parsed by `SKGlyphPath`) instead of
  their label, tinted in the game's HUD colours (attack red `#EB2121`, defend blue `#3B82F6`, dodge cyan `#28D9FF`,
  bash stun-star gold `#FEB200`; strafe stays neutral). Keep the paths and colours identical to Android's
  `ControlGlyphs.kt`. `btn_attack` (right trigger, axis 5, above Defend, at 0.664, 0.431) is added by `loadLayout` to
  layouts saved before it existed; the share fixtures are old exports without it, which still import.
- **The launcher turns.** `LauncherViewController` supports every orientation but upside down; the centre column
  has a portrait and a landscape constraint set (`portraitConstraints` / `landscapeConstraints`) swapped in
  `viewWillLayoutSubviews` by the view's aspect. `refreshOrientation` (from `viewDidAppear:`) asks the scene to
  follow the device again after the landscape-only game controller is dismissed. Open Folder opens the Files app on
  the Documents folder with `shareddocuments://`, and falls back to the folder picker only if that fails.
- `Natives/SKKeyboardBridge.{h,m}`: offscreen `UIKeyInput` first responder.
- **Touch routing differs by necessity.** iOS relies on UIKit hit testing: each control is
  a real subview with its own `UITouch`, and the overlay's `hitTest:` returns nil in the
  gaps so misses reach the GL surface. Android's overlay routes pointers by hand (ViewGroup
  dispatch would give one child the whole gesture). Both ports release every held control on
  layout rebuild, edit-mode toggle and Show-Controls-off, or a button latches.
- `GameViewController.m`: ⚙ / Keyboard chrome buttons (draggable in edit mode, 20 pt slop,
  persisted in `game_chrome_prefs`; the sword is drawn (`SKSwordImage`), SF Symbols has none); the overlay is sized to `surfaceView`, not `self.view`.

---

- **Combat buttons follow the game** (`PlaceHook`, `PlaceInstrumenter`, `SkClassLoader` in `external/bootstrap`, shared by
  both apps). The game's classes are obfuscated, but the place configs it streams keep their names. `SkClassLoader` rewrites
  `com.threerings.projectx.data.ProjectXSceneConfig` (the one base of every place config; Narya builds each through
  `Constructor.newInstance`) so every constructor calls `PlaceHook.placed(this)`; a `LevelSceneConfig` (also Training, Arena) or
  anything under `...projectx.dungeon.` is a level, any other config is not. `PlaceHook` runs in SK's own loader, which cannot see
  the bootstrap's, so it leaves `idle`/`combat`/`unavailable` in the system property `sk.place.state` and `SkBootstrap` polls it
  (250 ms) into `nativeCombatState` (0 out, 1 in, -1 unavailable). The app shows the combat buttons for everything but 0, so a
  failed hook (class renamed, rewrite error) means "always on with Show Controls", never "never". Rewriting needs JDK 25's
  `java.lang.classfile`. Verified on the emulator: character select and Haven hide them, an Arcade level shows them, Return to
  Haven hides them again. If a game update breaks it, `[SkBootstrap] place hook:` lines in the log say why.

## History (condensed)

- **JVM boot & staging.** `JavaLauncher.m` boots JRE 25 via `JLI_Launch`; `SKInstaller.m`
  stages jars/assets version-aware. The JRE and natives are codesigned at build time, so
  there is no dyld validation bypass.
- **Panama upcall stubs crash the JIT JVM.** The stub's blob header is written through the
  RX alias instead of the RW mirror of the code cache, so **any** upcall stub dies with
  SIGBUS `BUS_ADRALN` in `CodeBlob::CodeBlob` ← `UpcallStub::create`. Fixes:
  - LWJGL `Callback` classes: SK's GLFW is fully shadowed, so `sk-bootstrap.jar` shadows
    the `GLFW*Callback` classes. `assets/shadow/org/lwjgl/openal/SOFTSystemEventProc.java`
    does the same for OpenAL's device-event callback (address 0, so no device events). If a
    new `org.lwjgl.*Callback`/`*Proc` shows up in an `hs_err` under
    `UpcallLinker::make_upcall_stub`, shadow it the same way.
  - `sun.font.HBShaper` (JDK, cannot be shadowed): `-Dsun.font.layout.ffm=false`
    (`JavaLauncher.m`) selects the JNI HarfBuzz path. Unverified on device: a Mac test
    cannot run Java2D without the cacio agent.
- **Rendering.** `CAEAGLLayer`-backed `EAGLContext` with color + depth/stencil
  renderbuffers. gl4es fixes along the way: FBO 0 handling, a `glGetUniformLocation` NULL-name
  crash, `buffers.c` updating all VAOs in `glstate->vaos` rather than the active one, plus
  the heap corruption and ES3 formats described under *gl4es*.
- **Fonts (cacio).** `SunFontManager` only auto-registers the JRE font directory on Linux,
  so iOS needed a forced `registerFontDir()`, a hand-built `fonts.dir` XLFD mapping and a
  null-safe `findFont2D` fallback.
- **AWT / Java2D.** `awt_stubs.c` replaces `libawt_headless.dylib`; its exported symbol set
  had to be exact: over-stubbing shadowed real rendering-loop registration, under-stubbing
  produced `UnsatisfiedLinkError` on platform-backend `initIDs`.
- **Steam login.** frenchpress starts a QR sign-in that the user approves in the Steam mobile app, or,
  when they tap **Use username and password** (no second device), `SteamSession.signInWithPassword`
  collects credentials before connecting and signs in with `beginAuthSessionViaCredentials`; its
  authenticator always asks for a typed Steam Guard code. The password lives in memory only (`SKNativeBridge`
  hands it over once); only the refresh token is stored. Switching QR/form is a flag
  (`nativeSignInPasswordRequested`), separate from cancel (which means web account). Four more natives
  (`nativeShowSignInForm`, `nativeSignInPasswordRequested`, `nativeTakeSignInCredentials`,
  `nativeTakeSignInGuardCode`) are looked up one by one by `NativeBridgePrompt`, so QR works without them.
  Untested on a device: a real credentials/Guard login. The JVM talks
  to the UI through the `SkBootstrap` natives (`JavaLauncher.m`, `NativeBridge.m`). The sign-in runs
  first, in `SkBootstrap.signInToSteam`, before the updater and the game: it uses a loader of its own,
  stores the token and disconnects, and the game's frenchpress then signs in from the token. It is
  skipped when a token file exists, and a cancel sets `frenchpress.signInDeclined` so the game does not
  ask again. That sign-in is shown in portrait: `GameViewController` reports portrait while
  `signInInPortrait` is set (Steam, no token file), and the hide handler, which SkBootstrap fires once
  more when the phase is over, turns the screen landscape. The JVM is always given landscape
  dimensions, and the drawable is resized after the turn (rebuilt on the main thread while the render
  thread has not yet taken the context, else by the render thread). The natives:
  `nativeShowSignIn(url, modules)` and `nativeHideSignIn()` never block (the QR is drawn by
  `GameViewController` from the module grid, updated in place when Steam rotates the challenge), and
  `nativeSignInCancelled()` is polled by the JVM, so a Cancel needs no parked thread. A sign-in with no
  handler registered reports itself cancelled rather than waiting. A background task is held while the
  QR is up, because the Steam app takes the foreground; it lasts seconds, so frenchpress restarts the
  challenge if the connection dies. **Open Steam app** opens the challenge URL as a universal link
  (`UniversalLinksOnly`), which fails visibly instead of opening a web page. Untested on a device: that
  the Steam app accepts the link, and that a sign-in survives the app switch.
- **Input bridge.** Touch, on-screen controls, gamepad and keyboard/mouse all feed two shared
  native structures, a 4-int-record event ring buffer and a GLFW standard-layout gamepad
  mailbox, so SK never knows which producer it is hearing. Wire protocol is in
  `external/bootstrap/.../GLFW.java`; trigger axes rest at **−1**, not 0.

---

## Build & verification

```sh
make native                      # CMake build of the native app (builds the Rust pairing lib if missing)
make test                        # host-side tests (zip parsing, mouse buttons)
./scripts/build-gl4es-ios.sh     # -> out/gl4es/libgl4es.dylib
make package                     # -> .ipa in out/artifacts/
make sim-run                     # build + run in the iOS Simulator (scripts/sim/; SIM_ARGS=--fresh|--launcher-only)
```

Deploy to device via Xcode; the post-build phase re-runs `make xcode-payload`. Adding a
source file under `Natives/` needs `xcodegen generate`: `project.yml` globs the directory,
but `SKapsule.xcodeproj` is checked in and no build step regenerates it, so a missing run
shows up as `Undefined symbol: _OBJC_CLASS_$_…` long after `make native` passed.
