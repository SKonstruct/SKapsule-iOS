<p align="center">
  <img src=".github/icon-256.png" alt="SKapsule-iOS" width="112" height="112">
</p>

<h1 align="center">SKapsule-iOS</h1>

Play **Spiral Knights** on iPhone and iPad. SKapsule runs the real desktop game client on
your device: a bundled Java 25 runtime, the game's OpenGL renderer translated to OpenGL ES,
OpenAL audio, touch and controller support, and Web or Steam login (Steam by QR code, the Steam app, or username and password).

SKapsule is an unofficial fan project, not affiliated with or endorsed by
Grey Havens. It doesn't include the game: the client is downloaded from the official servers
on first launch, exactly like on desktop, and you play on your own account.

The Android version is [SKapsule](https://github.com/SKonstruct/SKapsule).

<p align="center">
  <img src="docs/images/home-landscape.webp" alt="The SKapsule launcher on iPhone in landscape: server picker, Web and Steam, Launch, JIT status and the news card" width="720">
</p>

## Highlights

| | |
| --- | --- |
| **Play** | The real desktop client on iPhone and iPad, on iOS or iPadOS 17.4 and later. Sign in with **Web**, or with **Steam** by QR code, the Steam app, or your username and password. |
| **Controls** | On-screen touch controls, Bluetooth controllers and keyboards, and mice and trackpads on iPad. **Edit Controls** moves, resizes and hides every control. Keep named presets, or export and import a layout as a file that also works on [SKapsule for Android](https://github.com/SKonstruct/SKapsule). |
| **JIT** | Required for a playable speed. SKapsule can enable it itself, or through StikDebug (see [Enabling JIT](#enabling-jit)). |
| **Graphics** | A resolution slider, **Sharpening**, **Sharp HUD**, **Shader effects** (experimental: ambient occlusion, bloom, colour grading) and an FPS counter; the settings are on the editor's Settings page (**Graphics Settings** in the sidebar opens it). |
| **Languages** | English, Arabic, German, Spanish, Estonian, French, Italian, Japanese, Polish, Brazilian Portuguese, Russian and Simplified and Traditional Chinese. See [Translating](#translating). |

## Contents

- [Requirements](#requirements)
- [Installing](#installing)
- [Enabling JIT](#enabling-jit)
- [Playing](#playing)
- [Troubleshooting](#troubleshooting)
- [Privacy](#privacy)
- [Building from source](#building-from-source)
- [Credits and licences](#credits-and-licences)

## Requirements

- An iPhone or iPad on **iOS/iPadOS 17.4 or later**. Development happens on iOS 26.
- **JIT**. It is not optional: without it the game falls back to an interpreter and is far
  too slow to play. SKapsule can enable it itself, or through the
  [StikDebug](https://github.com/StikDebug/StikDebug) app (see [Enabling JIT](#enabling-jit)).
- About **1.5 GB** of free space. The game downloads about 440 MB on first launch.

## Installing

SKapsule isn't in the App Store, so you install ("sideload") it with your own Apple ID. A free one is
enough. Pick the way that fits you:

| You have | Use | Good to know |
| --- | --- | --- |
| A Windows, Mac or Linux computer you can use **once** | [**SideStore**](#sidestore-recommended) (recommended) | Installs, updates and renews apps on the device itself afterwards |
| A Windows PC or Mac that is **often on at home** | [**AltStore Classic**](#altstore-classic) | Renews apps over your Wi-Fi, with no VPN |
| A Windows PC or Mac, and you want **no store app** | [**Sideloadly**](#sideloadly) | Installs one file; updates are by hand |
| **No computer**, and iOS 27 or later | [**SideInstaller**](#sideinstaller-no-computer) | Puts SideStore on the device from the device itself |

All four are free. Download them only from the sites linked here.

**What a free Apple ID allows** (Apple's rules, the same in every tool):

- Apps run for **7 days**, then need a refresh. Refreshing keeps your game and settings. An expired app only stops
  opening: refresh it and carry on.
- **3 sideloaded apps** at a time. SKapsule is one; SideStore or AltStore itself is another.
- **10 App IDs** a week. SKapsule uses two: the app and its JIT helper.

A paid Apple Developer account raises the 7 days to a year.

> **Keep the app extensions.** If the tool asks about SKapsule's app extensions, choose **Keep**. The extension is the
> JIT helper, and without it SKapsule can't turn on JIT by itself.

### SideStore (recommended)

You need the computer and a cable once.

1. On the computer, install [iloader](https://iloader.app). On Windows, install
   [iTunes](https://www.apple.com/itunes/download/win64) first.
2. Connect the device, unlock it and tap **Trust**. In iloader sign in with your Apple ID, select the device and choose
   **Install SideStore (Stable)**.
3. Below iOS 27, also make the pairing file for JIT while the cable is in: **Manage Pairing File** → **Export**, then
   send `pairingFile.plist` to the device (AirDrop, iCloud Drive or mail to yourself). On iOS 27 or later you don't need it.
4. On the device, [allow the app and turn on Developer Mode](#after-installing), then finish
   [SideStore's own setup](https://docs.sidestore.io/docs/installation/install). It uses a small VPN app to refresh.
5. In SideStore, add this source under **Sources**, then install SKapsule from it:

   ```
   https://raw.githubusercontent.com/SirDank/sources/main/apps.json
   ```

6. Open SideStore every few days and refresh. Its VPN must be on for that.

If SideStore won't sign in, install SKapsule straight from iloader: download `SKapsule.ipa` from
[Releases](https://github.com/SKonstruct/SKapsule-iOS/releases/latest) and choose **Import IPA**. You then repeat that
every 7 days.

### AltStore Classic

1. Install AltServer and AltStore with the official guide for
   [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) or
   [Mac](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos).
2. In AltStore, add the source above and install SKapsule from it.
3. Leave AltServer running. AltStore refreshes when the device and the computer are on the same Wi-Fi.

You need AltStore **Classic**. AltStore PAL is a different store and can't install SKapsule.

### Sideloadly

1. Install [Sideloadly](https://sideloadly.io) and download `SKapsule.ipa` from
   [Releases](https://github.com/SKonstruct/SKapsule-iOS/releases/latest).
2. Connect the device, drop the file into Sideloadly, enter your Apple ID and start.
3. Turn on automatic refresh, so the computer renews SKapsule when it sees the device.

For an update, sideload the new file over the old one with the same Apple ID.

### SideInstaller (no computer)

[SideInstaller](https://github.com/FrizzleM/SideInstaller) puts SideStore on the device without a computer. You need iOS 27
or later and Wi-Fi.

1. From the App Store, install [a-Shell mini](https://apps.apple.com/app/id1543537943) and
   [WireGuard](https://apps.apple.com/app/id1441195209), both free.
2. Open [sideinstaller.net/install.html](https://sideinstaller.net/install.html) in Safari on the device and follow steps 1
   to 3: add its Loopback file to WireGuard, turn it on and paste one line into a-Shell mini.
3. The page that opens in a-Shell pairs the device and asks for your Apple ID. Pick **SideStore** there and install it.
4. Continue with steps 4 to 6 of [SideStore](#sidestore-recommended).

Skip the **Legacy** certificates and the certificates for sale on that site: you don't need them. Use only the official
site and repository, because fakes exist.

[BariStore](https://barismd.github.io/BariStore/) is a newer alternative that also runs in a-Shell: a store of its own that
takes none of your three app slots. Add the source above in it and install SKapsule.

We haven't tested SKapsule with either.

### After installing

1. **Allow the app:** Settings → General → VPN & Device Management → your Apple ID → **Trust** (or **Allow**).
2. **Turn on Developer Mode:** Settings → Privacy & Security → Developer Mode, at the bottom. The device restarts.
   The entry appears once a sideloaded app is installed.
3. Open SKapsule and [turn on JIT](#enabling-jit).

### What doesn't work

- **"Free certificate" signers and websites** that need no Apple ID. They share company certificates, which Apple revokes
  without warning, and those installs lose `get-task-allow`, the permission JIT needs. The game would be unplayably slow.
- **LiveContainer.** Built-in JIT is unavailable inside it.

With your own paid certificate, any signer works as long as you use a **development** profile. If SKapsule says **"This
install lacks get-task-allow"**, the install was signed the wrong way: reinstall it with one of the four above.

A `SKapsule-TrollStore.tipa` is also built for devices TrollStore supports (see
[TrollStore](#trollstore-and-jailbreaks-before-ios-26)). It has not been tested.

## Enabling JIT

JIT lets the game run at full speed, and iOS turns it off again whenever SKapsule closes. You set it up once; after that
**Enable JIT** or **Launch** does the rest.

Open **JIT Setup** in the sidebar (or tap the **Enable JIT** pill when nothing is set up yet) and pick one way.
**Automatic** (the default) uses the StikDebug app when it is installed and the built-in method otherwise; picking a way
pins it, and **Choose automatically** undoes that.

### Built-in (recommended)

**1. Pair, once.** Turn on Wi-Fi and Developer Mode first.

- **iOS 27 or later:** choose **Pair on this iPhone** and tap **Start pairing**. Then open Settings → Privacy & Security →
  Developer Mode, tap **Pair with SKapsule** and enter the code SKapsule shows (also sent as a notification).
- **Below iOS 27:** choose **Use a pairing file** and pick the `pairingFile.plist` you exported from
  [iloader](https://iloader.app) on a computer. iloader marks Export as not recommended; it is fine here.

**2. Connect the VPN.** SKapsule reaches iOS through a VPN app that points back at your own device. No server is involved.

- Install [**Clash Mi**](https://apps.apple.com/app/id6744321968), a free app, from the App Store.
- In JIT Setup tap **Add SKapsule's profile**, confirm it in Clash Mi and choose it. By hand: in Clash Mi choose **Add
  Profile Link** and enter `https://skonstruct.github.io/skapsule/loopback.yaml`.
- Connect in Clash Mi, allow the VPN when iOS asks, and return to SKapsule.

If you already have **LocalDevVPN**, keep using it: SKapsule prefers it, and it comes back by itself. It is no longer in
the App Store for new users. iOS runs one VPN at a time, so switch if SideStore uses another one to refresh.

**3. Turn it on.** Tap **Check setup**, then **Enable JIT**. The first time, SKapsule downloads and mounts Apple's Developer
Disk Image, which takes a while. It stays mounted until the device restarts.

iOS asks for **Local Network** access the first time: SKapsule uses it to find your device's debug service on iOS 26 and
later, and to pair with itself on iOS 27.

Use Wi-Fi. Without it, connect the VPN on cellular data, then turn on Airplane Mode before returning to SKapsule. If
preparing keeps failing, restart the device or use **Reset Developer Disk Image** on the Enable page.

The pairing file is a credential for your whole device, so SKapsule keeps it where the Files app can't reach it. Don't
share yours.

### StikDebug

Already using [StikDebug](https://github.com/StikDebug/StikDebug)? Keep it paired and its VPN connected, then tap **Enable
JIT** in SKapsule. SKapsule hands StikDebug its JIT script in the same request, so there is
nothing to import.

Older StikDebug versions ignore that script. If the JIT pill never turns green, update
StikDebug, or import `skapsule-jit.js` from SKapsule's folder (**Open Folder** in the
sidebar) in StikDebug's Tools and assign it to SKapsule.

### TrollStore and jailbreaks (before iOS 26)

Before iOS 26 a process a debugger touched may make executable memory itself, so these two work
without a pairing file. **Use TrollStore** asks TrollStore to enable JIT whenever the game starts
(install SKapsule through TrollStore and turn on its URL Scheme setting). **Use a jailbreak** needs
a jailbreak that marks apps as debugged, such as Dopamine's **Allow JIT in Apps**; close SKapsule
completely and open it again after turning that on. From iOS 26 JIT also needs a debugger that
stays attached, so neither is offered there.

## Playing

1. Tap **Enable JIT** and wait for the pill to turn green ("JIT enabled").
2. Tap **Launch** and pick Web or Steam login.

If you tap **Launch** first, SKapsule asks for JIT itself and starts as soon as it is
granted. The first launch downloads the game, so give it a few minutes.

**Steam login.** The first Steam launch shows a QR code in portrait, before the screen turns
landscape for the game: scan it with the Steam mobile app on another device and approve, or tap **Open Steam
app** to approve on this one. With no second device, tap **Use username and password** and enter your Steam
Guard code when asked; the password is only used to sign in and is never saved. The sign-in is then remembered
(encrypted on this device) until you tap **Logout**. Cancel to go on without Steam.

**Controls.** On-screen touch controls appear in game. To rearrange them, tap ⚙ in game or
**Edit Controls** in the sidebar: drag controls around, show or hide each one, and change
their size, their opacity and the render resolution. The left stick has **Auto rotate player**: off, it never turns
the player; only the right stick (or a tap on the screen) does. Each stick has **Floating** (on for the left, off for
the right, which is then a fixed circle), and the right stick has **Attack when held**: off, it only aims. In a level,
holding it to charge gives haptic pulses (each control has its own **Haptic feedback** switch, the sidebar one for all), and **Map** (top right) opens the game's map. In game, the controls start hidden: the eye beside ⚙ turns **Show Controls** on and off until you close the game (ESC and the keyboard button stay), and the combat buttons show only in a level. **Layouts…** in the same panel keeps named
presets and exports or imports a layout as a `.json` file, which also works with SKapsule for Android.
Bluetooth controllers and keyboards are supported, and so are mice and trackpads on iPad (less tested).

**Graphics.** The settings panel (⚙ in game) also has **Show FPS counter** (on by default),
**Sharpening** (0 to 100%, off by default) and **Sharp HUD** (off by default). **Unlock lower resolutions** lets Resolution go down to 30% (60% otherwise); the game's UI needs Sharp HUD below about 578 px of surface height. Sharpening
and Sharp HUD draw the game off-screen first; Sharp HUD needs Resolution below 100% and draws the HUD at
the screen's full resolution, so the HUD comes out smaller. **Shader effects** (experimental, off by default)
add ambient occlusion, bloom and colour grading to the 3D scene, never the HUD; **Shader quality** goes from Low (the default) to Ultra:
Medium adds shadows and lamp light, High bounced light, Ultra floor reflections. They need OpenGL ES 3.

**Mods.** The **Mods** page in the sidebar lists every mod (`.zip`, `.jar`, `.modpack`) with its picture, author, size, type
and warnings. Switch mods on or off, search and filter, select several (long-press) to enable, disable or remove, and add files
from the Files picker. Presets remember which mods are on. **SirDank's Modpack**, the [Spiral Knights Modpack](https://github.com/SirDank/Spiral-Knights-Modpack),
is installed and updated there, with Cancel; it never deletes mods you added yourself. Mods apply by themselves when the folder or a
switch changes (or after a game update), and **Reset Game Files** restores the game's original files. A few config files that
often clash with game updates are never replaced, the same ones [KnightLauncher](https://github.com/lucasluqui/KnightLauncher)
skips. The order is automatic, with the broadest mod first so a small, targeted mod wins over a big one, unless you turn
**Automatic order** off and move mods yourself.

**Custom servers.** The **Server** picker above Web / Steam chooses Official or a saved server; the **+**
beside it adds one (address, port, and optionally its public key and client/content URLs) and the pencil
edits the selected one. The Web / Steam switch is Official's, so it is hidden for a private server. At launch the connection settings
are written into the game's `code/config.jar` (`deployment.properties`), as KnightLauncher does, and
Official's values are written back when you switch. A private server gets the game's own logon window, or your
saved login for it if you gave one (kept in the Keychain; the game's bootstrap drops it unless the game's
`server_host` is that server). Steam sign-in is unavailable while a private server is selected. With a game update pending the launch is refused until
you update on Official, since the updater would replace the edit.

**News.** The home screen shows current in-game events from the same feed as
[KnightLauncher](https://github.com/lucasluqui/KnightLauncher). Tap a card to open the event
page.

**Game Mode.** On iOS 18 and later, iOS turns on Game Mode while SKapsule runs, which cuts
background activity and lowers controller latency. iOS may skip it if you reopen the app
moments after closing it.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| "Couldn't enable JIT" | The message gives the reason. For built-in JIT it is usually the VPN not connected (in Clash Mi, check that the SKapsule profile is chosen), a missing pairing file, or the Developer Disk Image failing to mount. |
| JIT worked before and now fails | Connect the VPN again. After an iOS update, a reset or a changed passcode, pair again or make a new pairing file. |
| iloader, SideStore or AltStore says your Apple ID is wrong (-20970, -29004, 503) | Usually not your password: Apple changed its sign-in. Update the tool, wait a little and try again, and don't retry many times in a row. |
| SKapsule no longer opens, or "Unable to Verify App" | The 7 days ran out, or the device was offline. Refresh SKapsule in your store. Don't delete it: that removes the game too. |
| "This install lost SKapsule's JIT helper" | The app extensions were removed while installing. Reinstall and choose **Keep App Extensions**. |
| The JIT pill never turns green | With StikDebug, update it or assign the script by hand (see [StikDebug](#stikdebug)). |
| "This install lacks get-task-allow" | Reinstall with a method that keeps the entitlement (see [Installing](#installing)). |
| The game runs but is unplayably slow | It launched without JIT. |
| The game's interface is tiny | Raise **Resolution** in the ⚙ panel. The change applies immediately and is remembered. |
| The `home` folder looks empty in Files | The game's settings are in hidden folders. Connect the device to a Mac and browse SKapsule in Finder to see them. |

If the game crashes or misbehaves, open the sidebar and tap **Share Logs**, then attach the
files to a [bug report](https://github.com/SKonstruct/SKapsule-iOS/issues/new/choose):

| File | Contents |
| --- | --- |
| `latestlog.txt`, `latestlog.old.txt` | Everything the launcher and game printed, for this run and the one before |
| `hs_err_pid*.log` | Java crash report, if the game crashed |
| `vmlog-*.log`, `vmout-*.log` | Java runtime logs |

Logs are shared as they are and may contain your Steam account name. Skim them before
posting them publicly.

## Privacy

When the game crashes, SKapsule sends a crash report to Sentry. A report includes the device
model, iOS version, app version, whether JIT was active and, for a Java crash, the crash
report plus the end of the previous log. Passwords, tokens, email addresses and the app's
folder path are removed from the log before sending, but it can still contain your Steam
account name. Reports don't include your device name or location.

To stop sending them, turn off **Send crash reports** in the sidebar.

## Building from source

You need a Mac with Xcode, Homebrew, Git LFS, and JDK 25 and JDK 8 (CI uses Zulu). These
are the steps [CI](.github/workflows/build-ios.yml) runs:

```sh
git clone --recursive https://github.com/SKonstruct/SKapsule-iOS.git
cd SKapsule-iOS
brew install ant maven ninja wget ldid xcodegen rustup
rustup-init -y && rustup target add aarch64-apple-ios   # on-device pairing library

# JAVA_HOME must point at JDK 25 and JAVA8_HOME at JDK 8
./scripts/build-gl4es-ios.sh
./scripts/build-openal-ios.sh
./scripts/build-lwjgl3-ios.sh
./scripts/build-cacio-ios.sh
./scripts/build-frenchpress-ios.sh
./scripts/build-rppairing-ios.sh
./scripts/build-bootstrap.sh

./scripts/stage-app-assets.sh
make package RELEASE=1      # -> out/artifacts/com.skonstruct.skapsule-<version>.ipa
```

`make package TROLLSTORE_JIT_ENT=1` builds the TrollStore `.tipa`.

**Xcode.** Run `make native && make xcode-payload`, then build the `SKapsule` scheme in
`SKapsule.xcodeproj`. A post-build step re-stages the runtime, so a normal Run picks up
rebuilt components. An app started from Xcode can't get JIT, though, so launch it from the
home screen to play. After adding a source file under `Natives/`, run `xcodegen generate`.

Contributors: [CLAUDE.md](CLAUDE.md) has the project conventions and
[ENGINEERING.md](docs/ENGINEERING.md) the engineering notes and invariants.

## Credits and licences

SKapsule-iOS is free software under the [GNU GPL v3](LICENSE): you can use, study, change and
share it, and anything you distribute built from it must stay GPL-3.0 with its source. It
contains code adapted from Amethyst-iOS (GPL-3.0). The SKapsule and SKonstruct names, logo and icons are not covered
by this licence: all rights reserved. It builds on:

| Project | Used for | Licence |
| --- | --- | --- |
| [Amethyst-iOS](https://github.com/AngelAuraMC/Amethyst-iOS) | JIT script, launch code and build layout | GPL-3.0 |
| [AngelAuraMC OpenJDK build](https://github.com/AngelAuraMC/angelauramc-openjdk-build) | The bundled Java 25 runtime | GPLv2 with Classpath Exception |
| [gl4es](https://github.com/SKonstruct/gl4es) ([upstream](https://github.com/ptitSeb/gl4es)) | OpenGL to OpenGL ES | MIT |
| [OpenAL Soft](https://github.com/SKonstruct/openal-soft) ([upstream](https://github.com/kcat/openal-soft)) | Audio | LGPLv2 |
| [LWJGL 3](https://github.com/SKonstruct/lwjgl3) ([upstream](https://github.com/LWJGL/lwjgl3)) | Java bindings | BSD-3-Clause |
| [Caciocavallo](https://github.com/SKonstruct/caciocavallo17) | Headless AWT | GPLv2 with Classpath Exception |
| [idevice](https://github.com/jkcoxson/idevice) | On-device pairing (Rust crates, notices in the app's `legal` folder) | MIT |
| [StikJIT](https://github.com/StikDebug/StikJIT) | Built-in JIT | MPL-2.0, with one patch ([scripts/patches](scripts/patches)) |
| [bootstrap](https://github.com/SKonstruct/bootstrap) | Game bootstrap, shared with Android | MPL-2.0 |
| [frenchpress](https://github.com/SKonstruct/frenchpress) | Steam login | MPL-2.0 |
| [skgfx](https://github.com/SKonstruct/skgfx) | Graphics pass (FPS counter, sharpening, Sharp HUD, shader effects), shared with Android | MPL-2.0 |
| [Getdown](https://github.com/threerings/getdown) (the official client's build) | Game downloads and updates | |
| [DejaVu fonts](https://github.com/dejavu-fonts/dejavu-fonts) | Bundled fonts | [Bitstream Vera licence](assets/fonts/LICENSE) |
| [Unbounded](https://github.com/googlefonts/unbounded) | Title font | OFL-1.1 |
| [Simple Icons](https://simpleicons.org) | Buy Me a Coffee glyph | CC0 |

Spiral Knights is © Grey Havens, LLC.

If you enjoy SKapsule, you can [buy me a coffee](https://buymeacoffee.com/sirdankk).

## Translating

The text is in `Natives/en.lproj/Localizable.strings` (the key is the English text). Every language has the same file in
`Natives/<language>.lproj` (`ar`, `de`, `es`, `et`, `fr`, `it`, `ja`, `pl`, `pt-BR`, `ru`, `zh-Hans`, `zh-Hant`), a copy of
the English text until it is translated. Translate the right-hand side, keep `%@`, `%d`, `%ld` placeholders and `\n`.
`scripts/check-localizations.py` (run by `make test`) fails when a language lacks a key, has an unknown one or loses a
placeholder. New interface text is written `NSLocalizedString(@"English text", nil)`; refresh the English file with
`genstrings -q -u -o Natives/en.lproj Natives/*.m` and add the new keys to the other languages. A new language needs a
`.lproj` folder and an entry in `Info.plist` `CFBundleLocalizations`. The workflow, a prompt for a model and a review
checklist are in the SKradle repository's `docs/translating.md`.
