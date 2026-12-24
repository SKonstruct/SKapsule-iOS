# App Store and no-JIT feasibility

Findings as of 2026-12-23. Nothing here has been built yet. Section 5 is a self-contained test plan that a developer or
an agent can follow.

## 1. Summary

- **SKapsule-iOS can't go on the App Store as it is.** The blockers are structural: JIT, rights to the game, downloaded
  code, GPL-3.0 and private APIs.
- **A JVM is allowed.** JIT and downloaded code are not.
- **The best no-JIT route is GraalVM Native Image**, which compiles the game ahead of time (AOT). It would also remove
  the JIT setup from sideloaded builds.
- **Next step:** try it on macOS, before any iOS work (section 5).

## 2. App Store blockers

| Blocker            | Why it fails                                                                                                                              | What it would take                                                                                         |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| JIT                | Needs `get-task-allow` and an attached debugger, which App Store signing doesn't allow                                                    | A runtime that generates no code (section 3)                                                               |
| Rights to the game | Unofficial client for Grey Havens' game, servers and name (guidelines 5.2.1, 5.2.2)                                                       | Written permission from Grey Havens                                                                        |
| Downloaded code    | Guideline 2.5.2: Getdown, code mods and the Silverweave editor all fetch code and run it. The 4.7 exceptions don't appear to cover this   | Ship all code in the app, update it through app releases, drop code mods and the editor download           |
| GPL-3.0            | Widely considered incompatible with App Store terms, and the Amethyst-iOS code isn't ours to relicense                                    | Its authors' permission or a rewrite, plus legal review of the other GPL and LGPL parts, including OpenJDK |
| Private APIs       | `com.apple.private.*` entitlements, `csops`, `ptrace`, `posix_spawnp`, `NSExtension`, and a JIT helper declared as an AR viewer extension | Remove them; most exist only for JIT                                                                       |

Smaller items, worth doing only once those are solved:

- Add `PrivacyInfo.xcprivacy` (none exists), a privacy policy, App Privacy answers covering Sentry, and
  export-compliance answers.
- Remove the Buy Me a Coffee button and check any in-game purchase path (guideline 3.1.1).
- Get permission from the operator of the news service.

## 3. Ways to run without JIT

The bundled JRE is not expected to start on a device without JIT, because HotSpot generates even its interpreter into
executable memory (not tested). The simulator, or a device with a debugger attached, doesn't show otherwise.

| Option                                                                             | iOS status                                                                                                                                                      | Fit                                                                                                                      |
| ---------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| OpenJDK Zero interpreter                                                           | One developer [reports shipping it](https://medium.com/@thebaselab/how-i-got-openjdk-8-running-on-ios-and-releasing-on-app-store-56a7619c6452) on the App Store | Least work, but probably too slow for a 3D game                                                                          |
| GraalVM, [graalvm-mobile](https://github.com/NucleusFramework/graalvm-mobile) kits | Unofficial kits for GraalVM CE 25, latest 2026-11-17; two months old, and CI covers only the iOS simulator                                                      | **Best:** handles Java 25                                                                                                |
| GraalVM, [Gluon](https://github.com/gluonhq/substrate)                             | Maintained, but its newest [GraalVM build](https://github.com/gluonhq/graal/releases) is from the JDK 23 era (2024-09)                                          | Probably too old for Java 25 classes                                                                                     |
| [MobiVM](https://github.com/MobiVM/robovm) (RoboVM)                                | Active: 3.0.2 on 2026-12-11, iOS 27 bindings                                                                                                                    | Poor: [Android 12 class library](https://github.com/MobiVM/robovm/pull/867), roughly Java 8/11, with no records or Swing |
| Rewrite in Unity, Godot or Swift                                                   | Any                                                                                                                                                             | Not worth it: about 3,700 game classes plus the engine, protocol and asset formats, then a second client to maintain     |

### What the client looks like

From a scan of `projectx-pcode.jar`:

- 6,167 of its 8,723 classes are Java 25 bytecode.
- 153 classes reference LWJGL, 93 of them in `com.threerings.opengl`, so rendering is fairly contained.
- 163 classes in `projectx`, `opengl` and `tudey` reference AWT. Many look like editor tools; they haven't been
  separated from the ones the game needs.
- Networking, config loading and Guice use reflection, which Native Image must be told about at build time.
- Many class names are obfuscated.

gl4es, OpenAL, the touch controls and Steam login should mostly carry over. The engine,
[Clyde](https://github.com/threerings/clyde), is BSD. [Narya](https://github.com/threerings/narya) and
[Nenya](https://github.com/threerings/nenya) are LGPL-2.1, which is awkward on the App Store.

## 4. AOT outside the App Store

**Benefits**

- No StikDebug, LocalDevVPN, pairing file or `get-task-allow`.
- iOS updates that break JIT no longer matter.
- Faster start and no warm-up stutter (expected, not measured).
- One fewer app ID on a free Apple ID, since the JIT helper goes away.

**Costs**

- The app would contain Grey Havens' compiled code, so it can't be published without their permission. SKapsule ships
  none today.
- Every game code update needs a new build and a reinstall.
- Code mods and Silverweave stop working. Asset mods should be fine.
- Peak FPS may be lower than with JIT.

Android and desktop gain little, because JIT already works there.

### Automating the rebuilds

A scheduled workflow could check
[`getdown.txt`](https://gamemedia.spiralknights.com/spiral/latest/getdown.txt), download the new jars, regenerate the
metadata, build, smoke test and package the IPA.

- **Updates can be large.** Between versions `20261218170451` and `20261222191138`, 1,802 of the 8,863 files in
  `projectx-pcode.jar` changed. Reflection metadata must come from the jars each time, since obfuscated names can move.
- **Memory may be tight.** GitHub's standard arm64 macOS runner has
  [3 cores, 7 GB RAM and 14 GB disk](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). A
  self-hosted Mac is the alternative.
- **The repo must be private**, because the artifacts contain the game's code.
- **Keep JIT as the fallback** when the installed game version doesn't match the compiled one.

## 5. Test plan: Native Image on macOS

**Goal:** find out whether the desktop client can be compiled with GraalVM Native Image on Apple Silicon, by a script that
survives game updates. Don't start on iOS, and don't build the workflow or the JIT fallback yet.

### Setup

- Work in a new folder outside every SKonstruct repo. Don't edit or commit to any of them.
- On macOS the Steam install is `~/Library/Application Support/Steam/steamapps/common/Spiral Knights`. Copy from it and
  never modify it. If it has been modded, check that the copied jars are stock.
- `getdown.txt` lists the classpath and JVM arguments. The main class is `com.threerings.projectx.client.ProjectXApp`.
- Unpack GraalVM CE 25 for macOS arm64 inside the test folder. Leave the system `JAVA_HOME` alone.
- The output contains Grey Havens' code: keep it local and never upload it.

### Known risks

- **AWT/Swing:** support in plain GraalVM on macOS arm64 is unconfirmed. If it fails, try Liberica NIK or
  `external/caciocavallo17`.
- **Reflection:** used by Narya streaming (`com.threerings.io`), Clyde (`com.threerings.export`, `config`, `editor`),
  `com.threerings.delta` and Guice.
- **Runtime class definition:** Guice contains `defineClass` calls. Check whether its bytecode generation can be turned
  off.
- **Foreign Function API:** used by `com.threerings.froth` (Steam) and `com.threerings.discord`. Disable those features
  for the test if they block the build.
- **LWJGL:** needs its JNI and resource metadata, plus the `macos-arm64` natives.

### Steps

Stop and report if a step fails for a structural reason.

1. Run the copied client on the GraalVM JDK with JIT. Record startup time, memory and FPS as the baseline.
2. Build two small native images: a Swing window, and a `BufferedImage` with text drawn on it.
3. Run the client with the tracing agent while the account owner signs in and plays through login, character select, Haven
   and one level. An agent must not handle the credentials.
4. Script the whole build with no manual steps: read the version from the latest `getdown.txt`, download its jars, generate
   the metadata, build.
    - Generate the metadata by scanning the jars (`Streamable`, `Exportable`, Guice and so on).
    - Use the tracing agent only to find what the scan misses, then turn each gap into a scan rule. Don't hardcode
      obfuscated names.
5. Fix missing metadata until the binary reaches the title screen, then login, then a level.
6. Add an unattended smoke test, without login, that detects the title screen or a missing-metadata error and exits with
   pass or fail.
7. Run the script unchanged on a second game version. The two named in section 4 were both downloadable on 2026-12-23; if
   one is gone, use the next update.
8. Repeat the measurements from step 1. Add binary size, build time, GC pauses, and the build's peak memory and disk use.

### Result to report

- How far it got. The title screen is the minimum; a playable level is the real answer.
- The measurements against the baseline.
- Each blocker, with its error and whether fixing it needs the game's source.
- Whether the second version built and passed the smoke test with no manual changes. If it didn't, automated rebuilds
  won't hold up and JIT stays.
- Whether the build fits GitHub's standard runner.
- A go or no-go for trying `graalvm-mobile` on a real iOS device.
- What wasn't tested.

## Sources

- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), last updated 2026-10-16. Only 2.5.2
  was checked word for word; check the others before relying on them.
- [Native Image: Foreign Function and Memory API](https://docs.oracle.com/en/graalvm/jdk/25/docs/reference-manual/native-image/native-code-interoperability/ffm-api)
- [GraalVM 25 on macOS](https://docs.oracle.com/en/graalvm/jdk/25/docs/getting-started/macos)
- [Quarkus: AWT and Swing native executables](https://quarkus.io/blog/quarkus-desktop/)
