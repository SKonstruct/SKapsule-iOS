---
name: skapsule-ios-localizer
description: >-
  Translate or fix UI strings in SKapsule-iOS (Natives/*.lproj/Localizable.strings) for Spiral Knights in the 12
  supported languages, add a language, and verify keys and placeholders with scripts/check-localizations.py. Use when
  asked to translate, localize, fill in missing or untranslated strings, review a translation, or add a language.
---

# SKapsule-iOS UI Localizer

English (`Natives/en.lproj/Localizable.strings`) is the source. Targets, 12 languages:
`ar`, `de`, `es`, `et`, `fr`, `it`, `ja`, `pl`, `pt-BR`, `ru`, `zh-Hans`, `zh-Hant`.

## Paths

- Source: `Natives/en.lproj/Localizable.strings` (about 160 entries)
- Targets: `Natives/<lang>.lproj/Localizable.strings`, UTF-8 (keep it; `genstrings` writes UTF-16 for the English file,
  and the check reads both, but the repo's files are UTF-8)
- Languages the app lists: `Natives/Info.plist` `CFBundleLocalizations`
- Check: `scripts/check-localizations.py` (also run by `make test`)

## How the format works

Each entry is `"key" = "value";`. **The key is the English text.** Translate only the value. Every target file is a full
copy of the English file until translated, so a value equal to its key means "not translated yet" (or a name).

## Find what is left

From the repo root, list per language the entries whose value still equals the key. Translate them, except names and
symbols (`"Official"`, `"Web"`, `"- %@\n"`, `"Port"`, `"Server"` in languages that use the English word):

```bash
python3 - <<'EOF'
import glob, re
rx = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', re.M)
for f in sorted(glob.glob("Natives/*.lproj/Localizable.strings")):
    if "/en.lproj/" in f:
        continue
    same = [k for k, v in rx.findall(open(f, encoding="utf-8").read()) if k == v]
    print(f.split("/")[1], len(same), same)
EOF
```

Work one language at a time. The key is often a short label with no context: find where it is used
(`grep -rn 'NSLocalizedString(@"<key>"' Natives`) to see whether it is a button, a title or a sentence.

## Format rules

1. Keep every key **verbatim**, and the file's header comment, `;`, whitespace, blank lines and entry order. Never
   translate, change, add, remove or reorder keys. The check fails on a missing or unknown key.
2. **Placeholders** (`%@`, `%d`, `%ld`, `%s`, `%f`, positional `%1$@`, `%1$ld`): keep exactly as in the key; the check
   compares them as a set, so a positional one may move for grammar but is never dropped, added or edited. Keep `%%`
   for a literal percent sign (`%ld%%`).
3. **Escapes**: inner double quote as `\"`, newline as `\n`, backslash as `\\`. Leading and trailing spaces and `\n` in
   a key (`"  Checking…"`, `"\n\nWarnings:\n"`) belong to the layout: the value keeps the same ones. The check does not
   compare escapes or whitespace, so keep them yourself.
4. Never convert the file to another encoding or normalise quotes (the straight `"` delimiters are syntax; typographic
   quotes inside a value are fine for languages that use them).

## Translation rules

- **Never translate**: `SKapsule`, `SKradle`, `Spiral Knights`, `Steam`, `Steam Guard`, `Java`, `Discord`, `StikDebug`,
  `LocalDevVPN`, `Clash Mi`, `skapsule-jit.js`, `Tortodrone`, `Silverweave`, `Knight Launcher`, `Flamingo`, `Crucible`, `SirDank`,
  `Minecraft-style`, file and format names (`.json`, `.zip`, `.js`, `IPA`, `JAR`), URLs, version numbers.
- **Game terms** follow the official Spiral Knights localisation when there is one (`Crystal Energy`, `Mist Energy`,
  `Clockworks`, `Haven`, `Heat`, `Arsenal`, `Crowns`, `Depths`, `Vana`); otherwise keep the English term.
- **Length**: buttons, tabs and menu items are 1–3 words, the shortest natural form (they clip otherwise). Explanations
  are plain, friendly sentences, not word for word.
- **Register**: informal-polite software voice. `de`: avoid addressing the reader with "du"; prefer neutral or
  imperative wording. `fr`: "vous". `ru`: "вы". `ja`: です/ます.
- **Consistency**: one term per concept across the file (Mods, Servers, Settings, Launch, Tools, Backup, Restore,
  Players online). Search the file for the existing term first.
- `ja`, `zh-Hans`, `zh-Hant`: no spaces between words, full-width punctuation.
- `ar`: right-to-left UI. Keep Latin names, numbers and placeholders in place, use Western digits, never insert bidi
  control characters.
- Pure names, numbers and format fragments (`"- %@\n"`, `"Official"`, `"Web"`) are copied unchanged.
- The system permission texts in `Info.plist` (for example `NSLocalNetworkUsageDescription`) are not in these files and
  stay English; there is no `InfoPlist.strings` today.

## When the English file gains text (developer step, not translation)

New text is written `NSLocalizedString(@"English text", nil)`. Refresh the English file with
`genstrings -q -u -o Natives/en.lproj Natives/*.m`, then add the new keys to each other language **with the English text
as the value** (so the check passes), then translate them with this skill. Removed text leaves the key set when the
English file drops it; delete it from the others too.

## Add a language

A `Natives/<lang>.lproj/Localizable.strings` with every English key, and the language in `Info.plist`
`CFBundleLocalizations` (`zh-Hans` and `zh-Hant` are the script codes, not `zh-CN`/`zh-TW`). The check fails when the
plist lists a language without a folder.

## Verify

```bash
python3 scripts/check-localizations.py   # or: make test
```

Expect `localizations ok: <N> strings, 12 translated languages`. The check covers keys and placeholders only: it does
not look at escapes, whitespace, encoding, whether the value is still English, or whether the text fits. After a pass,
rerun the "find what is left" list and read one language's diff for stray English and changed whitespace. Report the
languages and counts changed, and what was left English on purpose.
