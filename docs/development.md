# Development

How to build, test, package, and release Tinycast.

## Requirements

- macOS 26 or later (Liquid Glass).
- Xcode 26 installed — it provides the SwiftUI macro plugin and SDK used to build.

## First-time setup

Create the `Tinycast Self-Signed` code-signing identity once — builds sign with it, which keeps the
macOS Accessibility grant from being forgotten every rebuild. Follow **[signing.md](signing.md) §1**
(a few `openssl`/`security` commands).

Then point Git at the versioned hooks directory so the pre-commit lint gate (below) is active:

```sh
git config core.hooksPath .githooks
```

## Build & run

Open the project in Xcode and run it:

```sh
open Tinycast.xcodeproj    # then press ⌘R
```

Or from the command line:

```sh
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug build
```

`xcodebuild` uses whatever `xcode-select` points at; if that's the Command Line Tools rather than
Xcode, prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (the SwiftUI
`@State`/`@FocusState` macros need Xcode's macOS platform).

`Tinycast.xcodeproj` is committed and generated from `project.yml` via
[XcodeGen](https://github.com/yonaskolb/XcodeGen) — after changing project settings in `project.yml`,
run `xcodegen generate` and commit the result.

### The dev channel

Debug builds are a separate channel: **`Tinycast Dev.app`**, bundle id `com.tinycast.app.dev`. Since
every persisted thing is keyed by bundle
id — `~/Library/Preferences/<id>.plist` (settings + hotkey bindings),
`~/Library/Caches/<id>/` (clipboard history, calculator history, exchange rates),
`~/Library/Application Support/<id>/` (the onboarding marker), the `SMAppService` login
item, and the Accessibility / Input Monitoring (TCC) grants — a build you run locally can't read or
clobber the installed app's state, and both can run side-by-side.

Consequences worth knowing:

- The dev build asks for Accessibility on its own the first time, and starts with **no** hotkeys bound
  and onboarding unseen. Grant + bind once; it persists across rebuilds (the fixed build path and the
  `Tinycast Self-Signed` identity keep the TCC grant alive).
- Don't bind the same global hotkey in both — whichever registered first wins.
- The Hyper Key's Caps Lock remap is `hidutil` state, which is **system-wide, not per-bundle**:
  quitting one build clears the remap for the other, which then needs a rebind (or relaunch) to
  restore it.

### Editor (VS Code) code-intelligence

Autocomplete / go-to-definition come from SourceKit-LSP driven by a `buildServer.json`. Generate it
once (it's machine-specific and git-ignored):

```sh
brew install xcode-build-server
xcode-build-server config -project Tinycast.xcodeproj -scheme Tinycast \
    --build_root "$PWD/build/DerivedData"
```

`--build_root` matches the fixed path the VS Code build task / F5 use, so the editor indexes what you
actually build. Do a build once (⌘⇧B or F5) to populate it. In VS Code, **F5** builds and launches the
app; changes always apply (fixed build path — no need to delete `build/`).

## Tests

Pure model tests use standalone harnesses. The separate `TinycastUITests` XCUITest scheme exercises
real Launcher input on an isolated, optimized app channel; see [launcher-performance.md](launcher-performance.md).
It requires an interactive desktop and is not part of headless CI.

The dynamic tool prototype uses [external backends and a JSON Lines UI protocol](dynamic-tools-proposal.md).
For isolated launcher-to-form measurement, see [Dynamic Tool open performance](dynamic-tool-open-performance.md).
From the repository root, compile its standalone model/transport harness with:

```sh
swiftc -swift-version 6 Tinycast/Features/DynamicTools/Model/*.swift \
    Tinycast/Features/DynamicTools/Service/*.swift Tools/dynamic-tools-test.swift -o /tmp/dynamic-tools-test
/tmp/dynamic-tools-test            # v3 protocol and state; no backend
```

Authoring resources live in [`Resources/DynamicToolAuthoring`](../Resources/DynamicToolAuthoring)
and copy as a folder into the app. To validate the GBNF with llama.cpp's `test-gbnf-validator`:

```sh
python3 Tools/dynamic-tool-grammar-test.py /path/to/test-gbnf-validator
```

The optional `--resources` argument also tests the built app's `Contents/Resources/DynamicToolAuthoring`.
The validator is a development tool only; no inference engine or validator ships with Tinycast.

### Try native Dynamic Tool inputs without installing

```sh
xcodegen generate
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$PWD/build/DynamicToolMaskDev" CODE_SIGN_IDENTITY=- build
open "$PWD/build/DynamicToolMaskDev/Build/Products/Debug/Tinycast Dev.app"
```

The Debug bundle is `com.tinycast.app.dev`; this neither replaces `/Applications/Tinycast.app` nor
shares its Tools directory. Use the Dev app’s **Settings → Dynamic Tools → Open Folder**, copy
or symlink the `.tinycast-tool` directory there, then **Reload**. Open tools from Settings if the stable and Dev launcher
shortcuts conflict. Read the authoring files under this build’s `Contents/Resources`,
not `/Applications`.

The standalone harness checks v3 transactions, mask geometry and alpha, and EXIF orientation
without a backend. For a desktop smoke test, exercise single/multiple picks and
Cancel, lasso a circle, subtract with the brush, Undo and Clear, and restore the same canvas after
a view temporarily hides it. Submit the oriented source and exported mask together to check alignment.

### Measure native Dynamic Tool drop completion

Build Debug as above, but don't open or install the app. On an unlocked desktop, run from a
terminal with Accessibility, Input Monitoring, and Screen Recording access. Leave the mouse alone
during the probe: it uses the upper-left portion of the primary display.

```sh
products="$PWD/build/DynamicToolMaskDev/Build/Products/Debug"
SCENARIO=all TRIALS=3 Tools/run-dynamic-tool-native-drop-probe.sh "$products"
ANIMATE=1 TRIALS=3 Tools/run-dynamic-tool-native-drop-probe.sh "$products"
```

The probe hosts the real Dynamic Tool view in an isolated process. A second process starts an
AppKit drag of a local JPEG; a session event tap records mouse-up. The display stream tracks magenta
drag-preview pixels separately from the green thumbnail published by the offline worker after 1.2 s.
The drop end is the **settled ghost-free frame**, not the source's end callback or a single
transient blank frame. Timestamped logs are left in the printed `/tmp/tinycast-native-drop.*`
directory. `ANIMATE=1` changes only the animation flag in the probe build. To compare the old
SwiftUI target, pass the pre-fix commit as the second argument. `FIXTURE` may point to a trusted
offline tool with the same log format and a drop region at the same coordinates.
The `all` suite also drops a SwiftUI component token within one process, rejects a text file, and
types into an input inside the drop region to check that the AppKit overlay doesn't intercept clicks.

### Check Dynamic Tool layout offscreen

The offscreen AppKit layout check measures the actual SwiftUI thumbnail in a width-limited row:

```sh
swiftc -swift-version 6 Tinycast/Features/DynamicTools/UI/{DynamicToolImage,DynamicToolDrag,DynamicToolStack,DynamicToolComposition,DynamicToolRenderProbe}.swift \
    Tinycast/Features/DynamicTools/Model/*.swift \
    Tinycast/Features/DynamicTools/Service/{DynamicToolImageFileLoader,DynamicToolMaskFiles}.swift \
    Tinycast/DesignSystem/{Theme,SymbolImage}.swift Tools/dynamic-tool-image-layout-test.swift -o /tmp/dynamic-tool-image-layout-test
/tmp/dynamic-tool-image-layout-test
```

Use the same offscreen AppKit approach to check the sized editor, Flow wrapping, and viewport:

```sh
src=Tinycast/Features/DynamicTools
swiftc -swift-version 6 "$src"/Model/*.swift \
    "$src"/UI/{DynamicToolTextEditor,DynamicToolFlowLayout,DynamicToolLayoutFrame}.swift \
    Tinycast/DesignSystem/Theme.swift Tools/dynamic-tool-composer-layout-test.swift \
    -o /tmp/tinycast-composer-layout-test
/tmp/tinycast-composer-layout-test /tmp/tinycast-flow-preview.png
```

To exercise Return, Shift+Return, key repeat, and marked text in both native multiline controls, run
the app-local keyboard fixture (no backend, global input injection, or Accessibility access):

```sh
swiftc -swift-version 6 Tinycast/Features/DynamicTools/UI/DynamicToolTextEditor.swift \
    Tinycast/DesignSystem/Theme.swift Tools/dynamic-tool-return-test.swift -o /tmp/tinycast-return-test
/tmp/tinycast-return-test
```

The v3 static transaction probe hosts the actual `DynamicToolView` without an external backend.
It also runs a local fixture that replaces two progress nodes in place with staged synthetic PNGs
and checks the committed replies, decode counts, and rendered pixels. Build Debug first and set
`products` to its `Build/Products/Debug` directory:

```sh
src=Tinycast/Features/DynamicTools
swiftc -swift-version 6 -I "$products" "$products"/{MarkdownUI,NetworkImage,cmark-gfm,cmark-gfm-extensions}.o \
    "$src"/Model/*.swift "$src"/Service/*.swift \
    $(find "$src/UI" -name '*.swift' ! -name DynamicToolCoordinator.swift) \
    Tinycast/DesignSystem/{Theme,SymbolImage,VisualEffectView}.swift Tinycast/Platform/{NotificationToken,CursorScreen}.swift \
    Tinycast/Windows/{AuxWindowController,AuxWindowPlacement}.swift \
    Tools/dynamic-tool-transaction-layout-test.swift -o /tmp/tinycast-v3-layout-test
/tmp/tinycast-v3-layout-test /tmp/tinycast-v3-preview.png /tmp/tinycast-v3-file-cards.png
```

The counters distinguish SwiftUI body evaluation, layout measurement/placement, and explicit image
decode. A shared parent can remeasure a sibling without reevaluating its body or decoding its image.

To compare native dialog chrome without a backend or input simulation, use
`Tools/dynamic-tool-dialog-layout-test.swift` instead of the transaction probe as `swiftc`'s entry
point. Pass an existing output directory; it writes screenshots of an AppKit sheet and the shipped
owned dialog window, and checks titlebar presence and the owner's key eligibility.

Use `Tools/dynamic-tool-resize-layout-test.swift` as the entry point for static resize checks. Pass an
existing output directory for the rendered PNGs. It uses only a local fixture worker and synthetic
images, resizes AppKit windows programmatically, and checks fitted bounds, same-ID frame retention,
the event stream, and decode upgrades at a simulated 2× backing scale.

Standalone harnesses:

```sh
swiftc -swift-version 6 Tinycast/Windows/AuxWindowPlacement.swift Tools/aux-window-placement-test.swift \
    -o /tmp/aux-window-placement-test && /tmp/aux-window-placement-test  # tool windows across display changes
swiftc -swift-version 6 Tinycast/Features/Launcher/Model/SearchRelevance.swift Tools/fuzz-test.swift \
    -o /tmp/fuzz-test && /tmp/fuzz-test                            # launcher matcher + field priority
swiftc -swift-version 6 Tinycast/Features/Launcher/Model/SearchRelevance.swift \
    Tinycast/Features/Launcher/Model/LauncherRankingStore.swift Tools/ranking-test.swift \
    -o /tmp/ranking-test && /tmp/ranking-test                      # learned launcher ranking
swiftc Tinycast/Features/Calculator/Model/*.swift Tools/calc-test.swift \
    -o /tmp/calc-test && /tmp/calc-test                           # calculator engine
swiftc -swift-version 6 Tinycast/Features/Clipboard/Model/ClipboardStore.swift Tools/clipboard-test.swift \
    -o /tmp/clipboard-test && /tmp/clipboard-test                 # clipboard store
swiftc -swift-version 6 Tinycast/Features/Launcher/Model/SearchScopes.swift Tools/scopes-test.swift \
    -o /tmp/scopes-test && /tmp/scopes-test                       # launcher search scopes
swiftc -swift-version 6 Tinycast/Features/Backup/Model/RaycastFormat.swift \
    Tinycast/Features/Backup/Model/RaycastV1Decoder.swift Tinycast/Features/Backup/Service/Gunzip.swift \
    Tinycast/Features/Clipboard/Model/ClipboardStore.swift Tools/raycast-test.swift \
    -o /tmp/raycast-test && /tmp/raycast-test                     # raycast format detect + v1 decode
swiftc -swift-version 6 Tinycast/Features/CustomCommands/Model/CustomCommand.swift \
    Tinycast/Features/CustomCommands/Service/ShellCommandRunner.swift Tools/custom-command-test.swift \
    -o /tmp/custom-command-test && /tmp/custom-command-test        # custom command store + runner
swiftc -swift-version 6 Tinycast/Features/HotKeys/Model/DoubleTapModifier.swift \
    Tinycast/Features/HotKeys/Model/DoubleTapDetector.swift \
    Tinycast/Features/HotKeys/Model/HyperKey.swift \
    Tinycast/Features/HotKeys/Model/KeyShortcut.swift \
    Tinycast/Features/HotKeys/Model/HotKeyBinding.swift \
    Tinycast/Features/SystemActions/Model/SystemAction.swift \
    Tinycast/Features/WindowManagement/Model/WindowCommand.swift Tools/hotkey-test.swift \
    -o /tmp/hotkey-test && /tmp/hotkey-test                        # hotkey models
swiftc -swift-version 6 Tinycast/DesignSystem/Theme.swift \
    Tinycast/Features/HotKeys/UI/CalloutPlacement.swift Tools/callout-test.swift \
    -o /tmp/callout-test && /tmp/callout-test                      # shortcut-recorder callout placement
swiftc -swift-version 6 Tinycast/Features/SystemActions/Model/SystemAction.swift Tools/system-action-test.swift \
    -o /tmp/system-action-test && /tmp/system-action-test        # system action metadata + safety
swiftc -swift-version 6 Tinycast/Features/SystemActions/Model/VolumeLevel.swift Tools/volume-test.swift \
    -o /tmp/volume-test && /tmp/volume-test                        # volume step grid + percentage
swiftc -swift-version 6 Tinycast/Features/WindowManagement/Model/WindowCommand.swift \
    Tinycast/Features/WindowManagement/Model/WindowLayout.swift \
    Tinycast/Features/WindowManagement/Model/WindowActionMemory.swift Tools/window-command-test.swift \
    -o /tmp/window-command-test && /tmp/window-command-test        # window geometry + action memory
swiftc -swift-version 6 Tinycast/Features/Uninstall/Model/UninstallTarget.swift \
    Tinycast/Features/Uninstall/Model/UninstallSearchRoot.swift Tinycast/Features/Uninstall/Model/UninstallRules.swift \
    Tinycast/Features/Uninstall/Model/AdministratorTrashPolicy.swift \
    Tinycast/Features/Uninstall/Model/UninstallProtection.swift Tinycast/Features/Uninstall/Model/UninstallPlan.swift \
    Tools/uninstall-test.swift -o /tmp/uninstall-test && /tmp/uninstall-test  # uninstall attribution + locking
swiftc -swift-version 6 Tinycast/Platform/Memo.swift Tools/memo-test.swift \
    -o /tmp/memo-test && /tmp/memo-test                           # reference memo semantics
swiftc -swift-version 6 Tinycast/Palette/PaletteRowIndex.swift \
    Tools/palette-selection-test.swift \
    -o /tmp/palette-selection-test && /tmp/palette-selection-test  # palette flat-selection row order
swiftc -swift-version 6 Tinycast/Features/Settings/SettingsKeys.swift \
    Tinycast/Features/Backup/Model/SettingsData.swift Tools/settings-backup-test.swift \
    -o /tmp/settings-backup-test && /tmp/settings-backup-test      # settings backup completeness
swiftc -swift-version 6 Tinycast/Features/Settings/LegacyFeatureCleanupRunner.swift \
    Tinycast/Features/Settings/LegacyFeatureCleanupCoordinator.swift Tools/legacy-feature-cleanup-test.swift \
    -o /tmp/legacy-feature-cleanup-test && /tmp/legacy-feature-cleanup-test
swiftc -O -swift-version 6 Tinycast/Features/Backup/Model/{SettingsBackup,SettingsData,RetiredFeatureCompatibility,RaycastFormat,RaycastV1Decoder,RaycastImport,RaycastImportV1,RaycastImportV2}.swift \
    Tinycast/Features/Backup/Service/{Gunzip,Scrypt}.swift Tinycast/Features/Settings/SettingsKeys.swift \
    Tinycast/Features/Clipboard/Model/ClipboardStore.swift Tinycast/Features/CustomCommands/Model/CustomCommand.swift \
    Tinycast/Features/HotKeys/Model/{KeyShortcut,HotKeyBinding,DoubleTapModifier,HyperKey}.swift \
    Tinycast/Features/SystemActions/Model/SystemAction.swift Tinycast/Features/WindowManagement/Model/WindowCommand.swift \
    Tools/backup-compatibility-test.swift -o /tmp/backup-compatibility-test && /tmp/backup-compatibility-test
```

`Tools/fuzz-test.swift` compiles the real `Tinycast/Features/Launcher/Model/SearchRelevance.swift`, which is why that
file must stay Foundation-only and pure. Alongside the fixed cases it runs a seeded randomized loop
(~100k queries) asserting that every score stays inside its field band, that the learned boost cap
can never lift one out, and that scoring is deterministic. The calc harness compiles the real engine
sources, which is why `Tinycast/Features/Calculator/Model/` must stay Foundation-only. The system-action harness
similarly keeps `SystemAction.swift` independent from AppKit and all command side effects. The
uninstall harness is the same idea taken furthest: it touches no filesystem at all, because
`UninstallScanner` hands the rules directory _names_ and the protection classifier takes its
environment facts as parameters.

The clipboard harness likewise compiles the real `ClipboardStore.swift`, so that file must keep to
Foundation + SQLite3 and depend on no other app source. Each case drives a store rooted in a
throwaway temp directory (`ClipboardStore(directory:)`), so a run can never reach a real history.

The custom-command harness spawns **real `/bin/zsh`** processes. Its shell-environment cases point
`ZDOTDIR` at a throwaway fixture directory (and unset `TERM_PROGRAM`), so a run can never read or write
the developer's own dotfiles. `/etc/zshrc` is still sourced for interactive shells, so the assertions
are relative — the fixture's alias resolves with `-i` and not without — rather than absolute.

The Raycast harness compiles the real format detector and v1 decoder, so both must stay Foundation +
CommonCrypto + Carbon (no AppKit). It builds its own v1 files in-process — a small embedded gzip blob
encrypted with `CCCrypt` — and feeds the mapper hand-written JSON, so no real `.rayconfig` is ever
committed. Turning payload values into Tinycast's own types lives in `RaycastImportV1`, which needs
AppKit and is covered by the app build instead. The format contract is in
[raycast-import.md](raycast-import.md).

The window-command harness compiles the real catalog, geometry and action memory (Foundation +
CoreGraphics — `CGRect`'s `Equatable` conformance lives in the CoreGraphics overlay, not Foundation).
It covers tiling, gaps, cycling, restore, display moves and the memory's reset rules against synthetic
`WindowLayout.Screen` values, plus a fuzz sweep over every command × gap × screen × degenerate window
frame. All of it runs headless because the layer is pure: `WindowMover` owns every `AXUIElement` call
and is deliberately not compiled in. The full contract is in
[window-management.md](window-management.md).

The palette-selection harness compiles `PaletteRowIndex`, the pure map from the flat selection index
to the visible row order, which is why that file must stay Foundation-only while it lives under
`Palette/`. It cannot import SwiftUI, so it tests no `body` — instead it asserts the row-order
contract the palette guarantees: the calculator card occupies index 0 when present, section headers
consume no index, empty sections are stepped over, `row(at:)` and `index(section:offset:)` invert each
other across a sweep of section shapes, and a clamped selection always resolves to a row.

## Formatting

Formatting is whatever Xcode's own reindent does — there's no formatter. The bar is CONTRIBUTING.md's
"builds clean": no new compiler warnings.

## Linting

```sh
brew install swiftlint periphery
```

Two tools, both configured at the repo root and both required to be at **zero** warnings/errors:

- **SwiftLint** (`.swiftlint.yml`) — style and correctness. Thresholds are tuned to this codebase's
  actual scale rather than the defaults (`AppCore.swift`'s single-owner size, the house style of a
  long single-line comment over wrapping one, `{` on its own line after a wrapped condition/signature)
  — see the comments in the config for the reasoning per rule. `CurrencyData.generated.swift`, `ThinScrollbar.swift`, `EdgeDissolve.swift` and `Tools/` are excluded
  (generated, off-limits per AGENTS.md, or outside the Xcode target, respectively — the same reasons
  `.periphery.yml` excludes them below). A handful of individual lines carry a narrow
  `// swiftlint:disable:this <rule>` with a reason in an adjacent comment (e.g. the provably-safe
  `as!` casts in `WindowMover.swift`, checked by `CFGetTypeID` the line
  before) — that is the pattern for a new justified exception; don't reach for a project-wide
  `disabled_rules` entry unless the whole codebase disagrees with a rule, the way it does with
  `opening_brace` and `optional_data_string_conversion`.

  ```sh
  swiftlint lint --strict       # what the hook runs
  swiftlint --fix                # auto-fixes the mechanical rules
  ```

- **Periphery** (`.periphery.yml`) — unused declarations. `retain_equatable_properties` and
  `retain_codable_properties` cover the biggest class of false positive: a synthesized `==`/`hash
  (into:)`/`Codable` implementation reads every stored property, but Periphery can't see synthesized
  code, so without those flags every memoization cache-key struct (`AppIndex.MatchKey` and friends)
  reports its fields as unused. A declaration consumed only by a `Tools/` harness (which Periphery,
  like SwiftLint, doesn't index) or held only for its RAII side effect (`WindowMover.terminationToken`)
  gets a one-line `// periphery:ignore` with the reason directly above it — use a plain hyphen, not an
  em dash, in that comment, since Periphery's directive parser splits on non-rule-name tokens and
  chokes on `—`.

  ```sh
  periphery scan --config .periphery.yml --strict   # what the hook runs
  ```

## Pre-commit hook

`.githooks/pre-commit` runs both tools and blocks the commit if either reports anything — see
**First-time setup** above for the one-time `git config core.hooksPath .githooks`. It fails loudly if
either binary is missing rather than silently skipping. Periphery does a real (incremental, not
clean) build to index the project, so an ordinary commit costs roughly what an incremental Xcode
build costs; that cost is the point — see the module docstring in `.githooks/pre-commit` for the exact
commands it runs. Neither tool runs in CI yet (`ci.yml` stays the fast Tools/-harness-only gate); the
hook is the enforcement point today.

## Generated data

The currency Swift data is emitted by a script and must never be hand-edited. It downloads its source;
regenerate it online:

```sh
node Tools/gen-currencies.js       # -> Tinycast/Features/Calculator/Model/CurrencyData.generated.swift
```

`gen-currencies.js` joins two sources on the ISO code: **Frankfurter**'s currency list (the same feed
`CurrencyRateStore` fetches rates from, so the table and the rate source can't drift apart) and
**Unicode CLDR**'s `en` currency data, which supplies display names, signs and the singular/plural
noun. It reads the pinned `cldr-json` checkout rather than the host's `Intl`, whose output shifts
with the local ICU version and would make the file unreproducible.

Only unambiguous data is emitted. Anything two currencies claim — `dollars`, `pounds`, `krona` — is
left out and decided by hand in `CalcCurrency.contested`, the one currency table still written by
hand. Re-run the script when a currency is added or retired; nothing breaks in the meantime, since
an unquoted code just reports "no exchange rate".

## Packaging a DMG

For a local signed DMG:

```sh
./build-dmg.sh            # -> build/Tinycast-<version>.dmg (version from project.yml)
./build-dmg.sh 0.5.7      # -> build/Tinycast-0.5.7.dmg
```

It builds a Release `Tinycast.app` signed with `Tinycast Self-Signed` and packs it (with an
`/Applications` symlink). Official per-channel releases (beta/stable) are built by CI — see
below and [`.github/workflows/release.yml`](../.github/workflows/release.yml).

## Signing & Gatekeeper

Both local builds and CI releases sign with the same stable `Tinycast Self-Signed` identity (not an
Apple Developer ID), so macOS quarantines a directly-downloaded DMG — the Homebrew cask strips that
automatically, and direct downloaders run `xattr -dr com.apple.quarantine "…/Tinycast.app"` once.
Full details in [signing.md](signing.md).

## Continuous integration

`.github/workflows/ci.yml` runs on every PR and every push to `main`, on a `macos-26` runner with
Xcode 26 (same selection step as the release workflow). It has one job, a merge gate; a new push
cancels the in-flight run for the same ref:

- **`test`** — every `Tools/*.swift` harness from [Tests](#tests) above, in order.

There is **no `xcodebuild` step**: a Debug build costs minutes on every run and the release workflow
builds before it ships anyway, so CI keeps to the one check that finishes in about a minute. A change
that compiles nowhere still turns the PR green — **build locally before you open one** (`xcodebuild
-project Tinycast.xcodeproj -scheme Tinycast -configuration Debug build`, or just ⌘B in Xcode).

Same commands locally: the harness block from [Tests](#tests).

## CI releases

`.github/workflows/release.yml` builds and publishes a DMG from GitHub Actions — no local machine
needed. Run it from the **Actions** tab (`Release` → **Run workflow**) and pick:

- **channel** — `beta` or `stable`. Each builds a distinct app
  (`Tinycast Beta.app` / `Tinycast.app`) with its own bundle id, alongside the local
  `Tinycast Dev.app` (above).
  Beta gets an auto-incrementing `-beta.N` suffix (`N` = the Actions run number)
  so re-running never collides; stable ships the version as-is.
- **version** — base semver, e.g. `0.2.0`.

It builds on a `macos-26` runner with Xcode 26 and publishes a GitHub Release tagged
`v<full-version>` with a versioned DMG asset (`Tinycast-<full-version>.dmg`), marked prerelease
for beta. On success it also bumps the matching cask in the tap (below).

### Homebrew tap automation

The release job's final step rewrites the `version` + `sha256` of the channel's cask (`tinycast`
or `tinycast@beta`) in the
[`homebrew-tinycast`](https://github.com/abue-ammar/homebrew-tinycast) tap and pushes. It needs a
`HOMEBREW_TAP_TOKEN` repo secret — a fine-grained PAT with **Contents: read/write** on the tap
repo. Without the secret the step logs a warning and skips (the release still publishes).

## Website

`.github/workflows/website.yml` builds `website/` (Vite + React + TS) and deploys it to GitHub
Pages at `https://abue-ammar.github.io/tinycast/` on every push to `main` that touches
`website/`. Enable it once via **Settings → Pages → Source = GitHub Actions**.

```sh
cd website && npm install && npm run dev     # local preview
```

## Legacy cleanup

Emoji, Snippets and Quicklinks are retired. Settings → General conditionally offers **Clean Up…**
while the running channel still has their files, preferences, sidecars or a pending cleanup staging
folder. Nothing is deleted or prompted at startup. Cancel makes no changes.

After confirmation, `LegacyFeatureCleanupRunner` revalidates only these fixed targets:

- `Application Support/<running-bundle-id>/Snippets/`
- `Application Support/<running-bundle-id>/quicklinks.sqlite3` and `-wal`, `-shm`, `-journal`
- `Caches/<running-bundle-id>/emoji-frequency.json`

The runner refuses symbolic-link ancestors/targets, unexpected types and another running app with
the same bundle identifier. It never opens or repairs the authored Quicklinks database. DB files are
moved without overwriting into `.tinycast-retired-quicklinks`, a private sibling folder with an
identity marker and an allowlisted complete content check, then that group is moved to Trash once.
Grouping is not atomic: failed moves attempt rollback; rollback failures are reported and staged
files remain discoverable for retry. A Trash failure retains the staged group. Unrecognized staging
contents fail closed and need manual inspection rather than automatic removal.

The fixed staging name is published only after its ownership marker is complete in an exclusively
created UUID sibling setup folder. Failed initialization trashes only this invocation's verified
metadata-only setup folder; originals and preferences remain untouched. If that Trash fails or setup
identity/contents change, the report names the leftover path. Ordinary retry can create fresh setup;
old UUID setup folders are never automatically claimed or trashed.

Only after a feature's file cleanup succeeds are its bounded UserDefaults keys cleared. Independent
feature successes are retained when another fails. Retried cleanup never touches another channel or
unrelated files. No database-wide discard, permanent file deletion or completion marker is used.
Like other path-based macOS file operations, validation cannot prevent an uncooperative process from
renaming ancestors between validation and a filesystem call; quit other channel copies before use.

`Tools/legacy-feature-cleanup-test.swift` uses isolated temporary fixture roots, a dedicated defaults
suite and injected Trash (a fixture-local rename), never actual app data or the real Trash. UI visual
sign-off and permission-dependent Trash behavior remain manual checks; do not run cleanup against
real data as a development test.
