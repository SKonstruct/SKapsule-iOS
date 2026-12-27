# Changelog

Notable changes per release. Versions are the git tags the IPAs are built from
(`vX.Y.Z` → `SKapsule.ipa` on that release). Before releasing, rename **Unreleased** to the new
version: the Release workflow publishes that section as the release notes.

## 2.2.0

### Added

- **Shader quality**: Low, Medium, High or Ultra, in the settings dialog. Medium adds live shadows from the area's light and light from its lamps, High adds light bounced between surfaces, and Ultra adds reflections on floors. Each step needs a stronger phone; Low, the look you know, is the default once **Shader effects** (experimental) are on.

### Changed

- **JIT Setup now works with Clash Mi**, a free app in the App Store. LocalDevVPN is no longer available there, so new players could not finish the setup. JIT Setup adds the profile and connects it for you to confirm; if you have LocalDevVPN, nothing changes.
- **Clearer help for JIT**: the pairing file steps use iloader, and SKapsule says so when an install lost its JIT helper.
- **The first download shows the time left**, and so does unpacking the game, which used to say nothing for minutes.
- **The game now shows its real lighting and materials**: compatibility mode is turned off and render effects on, once. Render quality starts at Low, and one you chose yourself stays. If something looks wrong or runs slowly, change them back in the game's options; your choice then stays.
- **The game's "cull transients" option is on** unless you turned it off yourself.
- **The touch controls start hidden.** Show them with the eye button once you need them; the choice is no longer kept for the next start.
- **The shader effects switch moved** from the side menu into the settings dialog, next to **Shader quality**, and changes the running game at once. The effects are still experimental and off until you turn them on.
- **Shader effects look better on snow and leaves**: shadows between leaves are soft instead of black, and bright snow no longer glows.
- **The home screen title now says SKapsule-iOS.**
- **The news card changes with a wave**, as in SKradle: a soft wave carries the new event in, picture and text together, and follows your finger when you swipe. In Low Power Mode the card keeps the plain slide; with Reduce Motion on it changes at once.
- **The side menu is wider**, and its switches keep clear of the camera.

### Fixed

- **The game no longer closes at once when JIT was only half enabled**, for example by a debugger app without SKapsule's script. It now says what is missing, waits, and goes on by itself once JIT is enabled.
- **Touch controls shown after the game has started work.** Starting with them hidden left them without any effect until a restart. The same goes for a controller connected while playing.
- **Knights look right with compatibility mode off.** Bodies, capes and limbs were bent out of shape, thrown about or painted solid white on some armour and costumes.
- **The world looks like it does on a computer with compatibility mode off.** Character and tree shadows, projected light, the liquid in glass tubes and some blurred effects were missing or wrong.
- **Long sessions use less memory.** What the previous area had loaded is now freed each time you change areas. It used to pile up, which is the likely cause of the game closing after a while with an out-of-memory error.
- **In Arabic, the news card's dots and link belong to the event on show.** They pointed at another one.

## 2.1.3

### Added

- **Map button**: opens and closes the game's map, top right. Like the other combat buttons it shows in a level.
- **Floating or fixed sticks**: in the controls editor, tap a stick and switch **Floating** on or off.
- **Right stick can aim only**: tap it in the editor and turn **Attack when held** off; the stick then only turns your knight, and you attack with the Attack button.
- **Event music**: while a game event runs, its music plays from the home screen until the game has loaded, fading in and out. Winterfest has the first one. **Event music** in the side menu sets the volume (0 turns it off), and it stays silent while another app plays music.
- **Haptic feedback per control**: tap a control in the editor to switch it. The side menu's switch is now **Global haptic feedback** and turns off all of them.

### Changed

- **Shared libraries under a new licence**: the bootstrap, Steam sign-in and graphics libraries are now under MPL-2.0. The app itself stays GPL-3.0.
- **The right stick is now fixed by default, and larger**: it shows as a plain circle that stays put. A size you set yourself is kept.
- **Titles use the SKonstruct typeface**, as on the website.
- **Charged attacks can be felt**: holding the right stick in a level pulses once it has been held a moment, and clicks when you let go.
- **A private server's saved password is better hidden**: it no longer sits in the game's environment. Code mods still run inside the game, so only install ones you trust.
- **A new opening**: the logo flies from the middle of the screen to its place beside the title, its pieces lock together, the title slides out from behind it and the rest follows.
- **Low Power Mode turns off shader effects, event effects and haptics**, also in the middle of a game. The side menu says so, and your own settings come back afterwards.
- **The Strafe button is gone for now**: it did nothing in the game. Auto rotate player keeps working.

### Fixed

- **"Auto rotate player" off works again**: the left stick moves your knight without turning them.
- **Launch stays off until the app has finished setting up**, also when mods are applied right after an app update.
- **Leaving the app while the game starts, or taking a while to sign in to Steam,** no longer shows "Spiral Knights did not finish starting".
- **A slow or missing connection no longer hangs the updater**: a downloaded game still starts, and a download that times out is tried once more.
- **Steam sign-in shows a new code after a dropped connection** instead of giving up.
- **An approved Steam sign-in survives a dropped connection**, so you do not have to scan again.
- **Logging back in after Steam's connection drops** no longer needs a restart.
- **Stuck updates give up sooner on a dead connection.**
- **Sharp HUD with shader effects**: the world no longer shows through the game's windows, and the effects no longer flicker on and off.
- **The game's right edge is no longer cut off** with "Avoid screen edges" on.
- **An out-of-date game updates again** instead of stopping with "The game's updater stopped responding".
- **Resetting or removing mods on an out-of-date game** now says to launch the game once to update it.
- **Steam sign-in**: the sign-in screen can no longer come back over the game after a reconnect, and a damaged saved key no longer blocks signing in for good.

## 2.1.2

### Fixed

- **Live events no longer vanish for some players**: the events service only answers a phone or computer that has asked for its status first (as Knight Launcher does at start), so the app now does that before loading the events.

## 2.1.1

### Fixed

- **Live events: the events service answered 500 to our request; it now sends a User-Agent and a per-install id the service accepts.**

## 2.1.0

### Added

- **E button** in the touch controls, below Strafe, for The Watch's interact key. It is added to existing layouts too.
- **A Mods page** (side menu, replaces "Get SirDank's modpack"). See every mod with its picture, author, size, type and warnings; switch mods on or off; search and filter; select several to enable, disable or remove; add `.zip`, `.jar` and `.modpack` files from the Files picker; save the mods you have on as a preset and switch between presets. SirDank's Modpack is installed and updated there, and can be cancelled. Turn off **Automatic order** to move mods up and down yourself.
- **Event effects.** While a game event runs (Winterfest for now) snow falls behind the home screen, Mods and Web Tools, never over the controls. It follows the phone's tilt, pauses when you leave the app and stops when the event ends. The server picker, JIT badge, Web Tools cards and mod cards turn to see-through frosted glass over it (the Web / Steam switch, search box, preset picker and filters too), and during Winterfest each of them, plus the Launch and Buy Me a Coffee buttons, the news card and the selected filter buttons, gets a white line of settled snow along its top edge. "Event effects" in the settings menu turns it off.
- **Silverweave** (side menu): the armor and model viewer from SKradle's editors pack, now on your device. The first open downloads the pack (about 16 MB, checked against its published checksum) and keeps it; if the game was updated since the pack was built, you are asked before it opens. The tool's windows show over the 3D view at a readable size, and take touch, the keyboard's Backspace, Enter, Tab and arrow keys, and a two-finger drag as the mouse wheel. Needs the game installed (launch it once).

### Changed

- The news card on the home screen now swipes both ways, wrapping from the first item to the last and back.
- **Haptic feedback** moved from the controls editor's Settings page to the side menu.
- **The game's start screen uses one of the game's own loading pictures** behind the glyph instead of black: the ready room by default, and while Winterfest runs the Grinchlin assault one.
- **Home credits**: "SirDank" and "SKradle" are in the brand pink, and SKradle links to https://skonstruct.github.io/skradle/.
- **A dark, not black, look.** The launcher, Mods page and sign-in dialogs sit on the app icon's near-black gradient (`#1F1F1F` to `#0E0E0E`, surfaces `#262626` and `#303030`, the new brand tokens) instead of flat black; the game view stays black.
- **News card**: taller, with the title at the top, the time left at the top right and all of the text along the bottom. The darkening is gone; the text has a shadow instead.
- **Players online** uses the Knight Launcher service's own count, as SKradle does; Steam's count times 1.4 is only the fallback when the service does not answer.
- **The settings menu is in sections**, with thin lines between them: mods, controls, graphics and web tools; game folder, reset and logs; web account, language and updates; links; logout.
- **An animated opening and loader.** The app starts on the glyph and the dark ground (the same picture as the system splash and the new iOS launch screen), the glyph's four pieces pulse in a wave while the home screen settles, then it flashes once and lifts away as the controls rise into place, top to bottom. It plays once per launch and is skipped when animations are turned off. While the game starts, the same glyph assembles and loops in place of the circular loader.
- **New app icon**: a larger pink glyph with a darker-pink outline. On iOS 18 and later it follows the Home Screen style (light, dark, tinted and, on iOS 26, clear) and gets the system glass look on iOS 26.
- **Mods you switch off are not applied, and `.jar` mods are read like `.zip` ones.** Applying mods follows the Mods page (enabled mods, in the order shown).
- **Spiral Knights websites inside the app.** "Web Tools" in the side menu opens the Auction House, Kozmas and the gate map viewer. Your sign-in is kept between runs, like a browser would. An open site stays open when you leave the page (the down arrow) and comes back when you reopen Web Tools, until you press Back to close it.
- **Haptic feedback on the touch controls.** Buttons, toggles and the sticks give a short tap when pressed. "Haptic feedback" in the side menu turns it off.
- **Your Steam login and the game's settings moved out of the Files app.** They now live in a private folder
  (`Library/SKapsule/home`) instead of `Documents/home`, so Files, Finder and file sharing no longer expose the login
  and the key that seals it. An existing `Documents/home` is moved over on the first launch.
- **Signing out of Steam also removes the key that sealed the saved login**, not just the login file.
- **Apply Mods and Remove Mods only keep the game's own resource bundles.** A `.jar` a mod dropped into the game's
  resources used to survive Remove Mods and be unpacked again on every apply; it is now deleted.
- Updated the game's underlying libraries: LWJGL 3.4.3 (windowing, input, graphics bindings; includes upstream's fix for a hang when quitting) and OpenAL Soft 1.25.2 (sound).

### Fixed

- **Graphics with Compatibility mode off:** other players, pets and NPCs showed as stretched colour streaks, then as floating hats and weapons with no body. Their skinning data now reaches the game's shaders, and the lighting highlight uploads correctly.
- **Strafe button** now also sends the keyboard Strafe key, so it works under every control scheme.
- **Auto Target** is off for existing installs that had no saved choice, as it already was for new ones.
- **Steam sign-in no longer fails with "problem authenticating with Steam" on accounts that never added Spiral Knights.** The app now requests the free game licence and retries once.
- **News banners are fetched again after 30 days**, so a picture changed behind the same address shows up (the old one stays if the refresh fails).
- **Game sound now plays with the silent switch on and comes back after a call or Siri interrupts it.**
- **A large Java memory setting is capped to what iOS will let the app use**, so the game is not killed for memory on 4 GB devices.
- **A damaged or tampered mod archive is refused** instead of unpacking with files missing, and the game's own settings
  files with accented characters are no longer wiped when a mod changes their text.
- **A mod that was skipped no longer applies its text changes**, a latched Strafe is released when the combat buttons hide,
  and a sign-in that ends early no longer keeps the screen in portrait.
- **The game's mouse cursor is drawn under dialogs and panels**, and the system pointer returns until the game's own cursor
  is showing.
- **Steam passwords with emoji or other characters outside the basic plane now sign in.** They used to reach the game
  garbled.
- **A damaged `config.jar` no longer stops every launch**: it is fetched again. A mod apply or Reset Game Files that was
  killed halfway is detected on the next launch and its resources are unpacked again.
- **Download Mods and Reset Game Files can no longer overlap a launch or an automatic apply**, and the server and Web/Steam
  choice are locked while a launch is being prepared.
- **"Pair again" and "Import a new pairing file" in JIT setup now take you to that page** instead of the first one.
- **Pairing no longer risks being killed by iOS when its background time runs out**, and a closed pipe or socket no longer
  ends the app.
- **A mod or reset that fails right away no longer leaves its progress dialog stuck on screen.**
- **The game no longer stops while starting when Discord is switched on in its options.** The Discord library only exists
  for desktop; the game now carries on without it.
- **Crash reports no longer label every device "Jailbroken".** The install type now follows the launch-time check.
- **The launcher releases its news banners when memory runs short** while the game is running.
- **The update check only trusts a link to this app's GitHub releases**, and crash reports no longer carry a saved
  web-login username.
- Player bodies, armor and weapons that were missing or torn into spikes with "Compatibility mode" off (character select) now draw: the graphics layer's per-bone matrices were being dropped by the driver.

## 2.0.0

### Added

- **A new default layout.** Bash sits beside the up arrow with Dodge a gap further on, the attacks 1-3 and Strafe
  stand in a column right of the left stick, and both sticks are the same, slightly larger size, so the right stick's
  pad meets the buttons above it. A layout made from an older default (every layout of the last release) is reset to it once, keeping your
  opacity (unless it was still the old default), **Show Controls**, resolution and **Auto rotate player**; a layout you shared or imported is not touched again.
- **Taps aim while the left stick moves you.** A tap on the game screen turns the player first; then, for as long as
  the left stick is still moving them, the stick cannot turn them away from where the tap aimed (good for shooting
  while you walk). Not yet tried with two fingers on a device.
- **The combat buttons follow the game.** They show in a level and hide in Haven, menus and on the character screen,
  with no switch to flip. The game tells the app when a level starts or ends; if it cannot, they show whenever
  **Show Controls** is on. The old switch for them is gone, and the keyboard
  button took the free place beside the eye.
- **Show Controls keeps ESC and the keyboard.** Turning the controls off no longer hides ESC or the keyboard button,
  so a menu can always be left.
- **Got a PC? Try SKradle!** under the credit on the launcher, with SKradle linking to its page.
- **Unlock lower resolutions.** A switch in the settings panel lets the Resolution slider go down to 30% (it stops at
  60% otherwise). Below about 578 px of surface height the game's own UI stops laying out, so use it with Sharp HUD
  on, which keeps the HUD at full size. Turning it off again lifts a lower setting back to 60%.
- **Auto rotate player.** A switch in the left stick's dialog, on by default. Off, the left stick never turns
  the player, so only the right stick does (while only the left stick moves you the player keeps facing where they are; the right stick and a tap turn them). It is saved and travels with shared layouts.
- **Graphics Settings** in the sidebar, below **Edit Controls**, opens the editor on its Settings page. **Avoid screen
  edges**, **Show FPS counter**, **Show mouse cursor**, **Sharpening** and **Sharp HUD** are there and no longer repeated in the sidebar.
- **Shader effects** (experimental, off by default; sidebar > **Shader effects**): ambient occlusion, bloom and colour grading on
  the 3D scene, never on the HUD, from skgfx. They need OpenGL ES 3 (or the depth-texture extensions) and do nothing on a
  device without them. Lighter than on desktop (6 occlusion samples, a 5-tap blur, a quarter-size bloom); not yet measured on a phone.
- **Languages.** The app has string files for Arabic, German, Spanish, Estonian, French, Italian, Japanese, Polish,
  Brazilian Portuguese, Russian and Simplified and Traditional Chinese; pick one in iOS Settings > SKapsule > Language
  (text not translated yet shows in English). The interface text now goes through `NSLocalizedString`.
- **A credit.** "Built with ♥ by SirDank" in the top-left corner of the main screen, quiet and grey with a
  pink heart; the name opens the author's site.
- **FPS counter.** A small "FPS 55" at the top centre, on by default. **Show FPS counter** in the
  settings panel (tap ⚙ in game) turns it off.
- **Sharpening.** A slider in the same panel sharpens the picture on its way to the screen, which is what
  you want when **Resolution** is below 100%: the game is drawn smaller and stretched, and sharpening
  brings the edges back. 0% (the default) leaves the picture as it was.
- **Sharp HUD.** Below 100% resolution the HUD is drawn small and stretched too, so its text
  is soft. With this on, the scene stays at your resolution and the HUD is drawn at the screen's full
  resolution, so its text is crisp. The HUD is then smaller, so raise the game's own UI scale. Off by default.
- **Layouts: presets, export and import.** **Layouts…** in the Edit Controls panel keeps named presets of your
  control layout (plus the built-in default), and exports or imports one as a `.json` file through the Files
  picker. A layout exported here imports on SKapsule for Android, and the other way round. Only the arrangement
  travels: where each control sits, its size and whether it shows, plus opacity. Resolution
  and **Show Controls** stay yours, and a file can never change what a control does. Importing saves a new
  preset and asks before applying it.
- **Mods apply by themselves.** There is no Apply Mods button: when the mods folder changes (a download, or a
  mod you added) or the game updates, SKapsule applies the mods when you open the launcher, and restores the game
  once if you remove every mod. **Remove Mods** is now **Reset Game Files**; the mods already in the folder stay
  unapplied after it until the folder changes.
- **The game's own mouse cursor.** **Show mouse cursor** in the editor's Settings tab shows
  Spiral Knights' real cursor, the one the game draws on desktop, where the game last saw the pointer. It follows a
  finger, a trackpad or an external mouse, and a mouse's own pointer is hidden while it shows, so there is only one.
  On by default.
- **Avoid screen edges in the editor.** The Settings tab has the switch, and it re-insets the game at once.
- **A calmer touch-controls editor.** A tab strip at the top switches between **Edit** and **Settings**. On Edit,
  the small dialog for the selected control only appears when something is selected, and it docks away from
  that control so it never covers what you are dragging. Settings shows the full panel with the controls
  visible but untouchable.
  The tab strip is Edit | Settings: the settings button closes the editor.
- **A tidier sidebar.** The description under **Send crash reports** is
  gone, and the settings sidebar runs to the bottom edge of the screen.
- **Floating thumb sticks.** Each stick gets a square pad and appears where your thumb lands inside
  it, following the thumb but never leaving the pad, with a faint ghost where it waits. A touch outside the pad
  reaches the game, and buttons over the pad still win it. Drag a pad anywhere in the editor. The fixed round sticks
  and the **Floating left stick** and **Floating right stick** switches are gone: this is the only kind.
- **An Attack button.** A hold button above **Defend**, the same primary attack as the right stick, for a thumb
  that would rather not use the stick. Layouts you already have get it at that spot.
- **Icons on the combat buttons.** Strafe, Defend, Attack, Dodge and Bash show an icon instead of text, in the
  game's colours: red for Attack, blue for Defend, light blue for Dodge and yellow (the stun colour) for Bash.
- **The main screen turns sideways.** It is no longer locked to portrait: in landscape the title and news sit on the
  left and the server, mode and **Launch** on the right.
- **The modpack button says what to do.** It reads **Get SirDank's Modpack**, **Update Modpack** when the modpack
  has changed, or **Modpack up to date**. SKapsule asks GitHub once when it starts.

### Fixed

- **A failed game update shows its error at once.** The launcher waited two minutes for a stall before reporting
  "the updater stopped responding"; it now reports what the updater failed on straight away.
- **Mods cannot replace the protected game configs through a different spelling of their path** (`./config/...`,
  `config//...`, `a/../config/...`).
- **Game log no longer stops partway.** A signal arriving while the log was being copied ended the copy, and the game
  stalled once the log pipe filled.
- **The right stick turns the player again when Auto rotate player is off.** Strafe was held the whole time, and the
  game keeps the player facing where they are while it is held. It is now held only while the left stick moves the
  player alone; the right stick (and a tap) turn them freely.
- **Strafe stays on after changing a pet or gear in a level.** The game dropped it after a menu tap while the button
  still showed it on. After a tap that reaches the game, a latched Strafe is now pressed again. Not yet tried in a level.
- **The JIT Setup sheet no longer leaves a gap under its buttons** where the home indicator's safe area was reserved.
- **Typing in the game's text boxes works as you type.** The text showed up but did nothing (a search or filter did not
  update, a form did not enable) until Enter or Backspace was pressed. The on-screen keyboard now sends each
  character the way a desktop keyboard does, key press then the character then key release.
- **The settings, Show Controls and keyboard buttons move freely.** Dragging one stepped along in jumps of 20 points instead
  of following your finger; it now follows it exactly once you pass the tap threshold.
- **The buttons along the bottom can be selected in the control editor.** Taps on buttons 2 to 6 were ignored, because
  the hidden Settings panel still claimed the middle of the screen. The standalone editor also asks the system to defer
  its bottom-edge swipe, as the game screen does.
- **Mods apply in a fixed order.** They used to apply in whatever order iOS listed the files, so which mod won a
  clash could differ between devices. The mods that change the most files now go first and equal ones by name, so a
  small, targeted mod wins over a broad one (the same rule as SKradle and SKapsule for Android). There is nothing to
  sort by hand.

### Changed

- **The event card** is 15% taller, and its **Ends in** chip uses the brand colours (pink, or amber with black text
  when the event is nearly over) with even padding on both sides.
- **Auto Target** starts off on a fresh install (the game turns it on by default); an existing install keeps its choice.
- **A button for Show Controls.** An eye beside the settings button turns **Show Controls** on and off, and stays on
  screen when the controls are off, so they are one tap from coming back.
- **The settings panel is easier to use.** Each slider has the panel's full width on its own row, its title shows the
  current value, and a reset icon at the end puts it back to the default (Opacity, Resolution, Sharpening, and a
  control's Scale). The heading is gone, the switches come first and then the sliders (Opacity, Resolution, Sharpening), **Layouts…** and **Reset Layout** share a row in the SKonstruct colours, and
  Sharp HUD is no longer marked experimental.
- **Steam sign-in is by QR code, the Steam app, or your username and password.** The first Steam launch
  shows a QR code in portrait, before the game starts and the screen turns landscape: scan it with the Steam mobile app and approve, or tap **Open Steam app**.
  With no second device to show the code to, tap **Use username and password** instead and enter your Steam
  Guard code when asked. The password is only used to sign in; SKapsule keeps just the sign-in token, as before. If you were signed
  in you stay signed in. **Cancel** carries on without Steam.
- **The events on the home screen slide.** Instead of fading from one to the next, the card slides every 8 seconds
  and you can swipe between events; dots show how many there are and which one you are on.
- **A new default touch layout.** The buttons are laid out on a grid (the sticks mirror each other, the right cluster
  is two columns, the bottom row has one even spacing), the sticks float, and opacity starts at half of the slider
  (it was 40%, then full). Every button, ESC included, is a fifth smaller. **Reset Layout** and new installs get it;
  layouts you already saved keep their positions and opacity, and the smaller buttons apply to them too.
- **The Steam sign-in dialog uses the SKonstruct colours** (from the brand tokens), including the new
  username and password form.
- **The settings, Show Controls and keyboard buttons match the other buttons.** They use the same translucent fill and the same
  opacity, including the boost while you arrange controls. Their default spot moved to the top, level with ESC.
- **The control editor's dialog opens in the middle of the screen**, or as near to it as it can be while clearing the selected control.
- **Open Folder goes straight to the Files app**, on the game folder, instead of a folder picker.
- **The default memory limit for the game is now 1024 MB** (it was 768 MB). It applies if you never changed
  the setting, and it is only a ceiling: the game still starts small and takes what it needs.
- **The game now runs with two more of KnightLauncher's recommended settings.** Its own requests to run
  garbage collection are ignored, which avoids some freezes, and textures it no longer uses are released
  sooner.
- **Built-in JIT is updated to StikJIT 2.0.** It checks more carefully for a broken connection before
  trying, and no longer leaves handles open when it fails.
- The graphics and audio libraries are updated to their latest upstream versions (rendering fixes and
  new OpenGL features, and many OpenAL Soft changes).

## 1.0.4

### Fixed

- **Game froze when opening the friends list with Steam sign-in.** The game's 10 November update added a
  Steam call the Steam stand-in did not have, which stopped the game's render loop. The friends list now
  opens.

## 1.0.3

### Added

- **Connect to custom servers.** A **Server** picker above Web / Steam lists Official and the servers you
  add: tap it to choose one, and use the **+** beside it to add a server (name, address, port, and
  optionally the server's public key, client and content URLs and a username and password for quick
  login, kept in the Keychain and only handed to the game if the game is set up for that server) or the
  pencil to edit or delete the selected one. The chosen server is written into the game's `config.jar` at
  every launch, so switching back to Official undoes it. A private server uses the game's own logon
  window, so the Web / Steam switch is hidden while one is selected. If the game has an update pending, the
  launcher asks you to update on Official first, because the updater would otherwise replace the edit
  and quietly connect you to Official.
- **JIT Setup has an Automatic method** (the default): it uses the StikDebug app when it is installed
  and built-in JIT otherwise. You can still pin either one.
- **Built-in JIT connects LocalDevVPN for you.** If it isn't routing, SKapsule opens LocalDevVPN to
  connect, and carries on when you come back. Failures explain a replaced pairing file, another VPN,
  or cellular data (which breaks LocalDevVPN's loopback).
- **A pairing file left at `Documents/pairingFile.plist`** (where iloader and most JIT apps put it) is
  picked up automatically, like the one under `StikJIT/`.
- **JIT Setup is a bottom sheet** with every way to get JIT and its numbered steps: pair on this
  device, use a pairing file, StikDebug, TrollStore and a jailbreak (both before iOS 26). It walks
  through LocalDevVPN, Check setup and Enable JIT, and says what to do when one of them fails.
- **Pair on This Device** (iOS 27 and later): built-in JIT can now make its own pairing file, with no
  computer. Start it in the sheet, then in Settings > Privacy & Security > Developer Mode tap "Pair with
  SKapsule" and enter the code shown. The pairing keeps running while you are in Settings.
- iOS now asks for **Local Network** access: built-in JIT needs it on iOS 26 and later to find the
  device's debug service, and a private server on your network needs it to be reached.

### Changed

- **Built-in JIT on iOS 26 and later looks up the device's debug port** instead of assuming one, and
  its debugger now handles JIT memory at any address (a bundled StikJIT patch). Both are for devices where
  the old assumptions failed; they have not been tested on every device.
- **A JIT request nothing answers no longer kills the app silently.** The game screen says JIT was not
  enabled and what to do.

## 1.0.2

### Fixed

- **Mods can no longer replace the behavior, spawn table and variant table configs** (`config/behavior`,
  `spawn_table`, `variant_table`, `.dat` and `.xml`). The protected list was still six entries short of
  KnightLauncher's.
- **A first launch that downloads the game could be called a failed start.** The 90-second start
  timer ran from the moment the game launched, even while the download was reporting progress. It now
  restarts with every status message, so only 90 seconds of silence counts.
- **Apply Mods before the game has been launched once** asks for a launch first and no longer sends an
  error report, and cancelling the JIT wait is no longer reported as a failure.

## 1.0.1

### Added

- **Check for Updates** in the sidebar asks GitHub right away (the automatic check can be up to six
  hours old) and always answers: update available (with a link to the release), up to date, or
  couldn't check.

### Security

- **Mod archives are parsed defensively**: sizes are capped before anything is allocated, offsets
  are range-checked, `mod.json` values are type-checked, and locale bundle names cannot leave the
  extracted folder. Archives with data descriptors, which the old reader missed, now read correctly.
- **The news feed's cleartext exception is limited to `flamingo.knightlauncher.com`** (it had covered
  every knightlauncher.com subdomain), and links from the feed open only if they are http(s).
- **Crash reports and Share Logs scrub more**: Authorization headers, JSON tokens, SteamIDs and
  passwords containing spaces.
- Dead code is gone: the unused dyld-signature bypass and its fishhook dependency are no longer
  compiled. The JDK's license files now ship inside the app.
- Build: release workflows pin actions to commits, check the new version is higher than the last
  release, and fail if the app is missing its runtime or natives. `make test` runs host-side tests
  of the zip code. libffi and shaderc downloads in the LWJGL build are pinned and checksummed.

### Fixed

- **Mods whose `mod.json` ends with a trailing comma** (several in the modpack) are read, so their
  name and type are no longer lost.
- **Mouse and trackpad buttons are tracked separately.** Letting go of the left button and quickly
  pressing the right (charge, release, shield) could be delayed or register wrongly, because the
  button was fixed when the click began. Each button's press and release now follows the pointer's
  button state.
- **A fresh update could show in yellow as a "development build"** (`SKapsule v1.0.1-dev`). The remembered
  answer of the update check (kept for six hours) survived an update. It now belongs to the installed
  version, and Check for Updates repaints the title.
- **Download Modpack deleted your own mods** from the mods folder. It now removes only files an
  earlier download added, checks every file against GitHub before keeping it, and says when
  some failed.
- **Apply Mods could leave the game half-modded** (for example on a full disk). It now stops, keeps
  the game files as they were and tells you why. It also keeps going briefly if you switch apps.
- **The game could be killed when you left the app** (or pulled down Control Center). Rendering now
  pauses while SKapsule is not active.
- **The update notice could be hidden** by the player count. It now has its own line, and Check for
  Updates shows "Checking..." and ignores repeated taps.
- **A stalled game download is reported** after two minutes without progress, instead of sitting on
  "Validating". The updater is also given a message for every way it can fail.
- **A timed-out or offline Steam sign-in no longer discards your saved login.** Only Steam
  rejecting the token does.
- **Steam Guard prompts could fail to appear** over another dialog, and the game then waited forever.
  They now wait their turn and give up after a few minutes.
- **Built-in JIT could hang** on "Enabling" if the helper stopped answering. It now times out with a
  message.
- The Steam login text no longer says nothing is stored: a login token is kept encrypted so you stay
  signed in, never the password. The game files and that token are excluded from device backups.

## 1.0.0

First public release.

### Added

- Runs the real Spiral Knights desktop client on iPhone and iPad: a bundled Java 25 runtime,
  the game's OpenGL renderer through gl4es, OpenAL audio, and Web or Steam login (including
  Steam Guard). The game downloads from the official servers on first launch.
- **Built-in JIT**: a bundled helper enables JIT with a pairing file and LocalDevVPN, no other
  app needed. The StikDebug app still works, and is handed the JIT script automatically.
- **Touch controls** with an editor (position, visibility, size, opacity, resolution), also
  reachable from the sidebar before launching. Bluetooth controllers, keyboards, and mice and
  trackpads on iPad.
- **Mods**: download the Spiral Knights Modpack, apply, and remove, restoring the game's own
  files. Configs that clash with game updates are never replaced.
- **News card** with the current in-game events, from the same feed as KnightLauncher.
- **Game Mode** on iOS 18 and later.
- **Crash reporting** to Sentry, scrubbed of credentials and emails, with a switch in the
  sidebar. **Share Logs** collects every log a bug report needs.
- Update notice on the home screen when a newer release exists.
- Buy Me a Coffee button on the home screen.

### Requirements

- iOS/iPadOS 17.4 or later, and JIT.
