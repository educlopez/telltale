# AGENTS.md

Guidance for coding agents working on Sundial, a native macOS app (SwiftUI) that shows and manages the launchd agents in `~/Library/LaunchAgents`.

## Build and test

```sh
xcodegen generate     # after adding, removing or renaming any file; the .xcodeproj is generated and not committed
xcodebuild -project Sundial.xcodeproj -scheme Sundial -derivedDataPath build \
  -destination 'platform=macOS,arch=arm64' test
./scripts/install.sh  # Release build into ~/Applications/Sundial.app
```

Requirements: macOS 26 or later, Xcode 26 or later, XcodeGen (`brew install xcodegen`).

A change is done when the build has no errors and no warnings, and every test passes. For any UI change, also look at it:

- **Snapshot tests**: `mkdir -p /tmp/sundial-snapshots`, run the tests, then read the PNGs written there. They render with sample data from `DemoData`.
- **The real window**: run the Debug build with `--demo` (`open build/Build/Products/Debug/Sundial.app --args --demo`). Demo mode shows sample routines and never calls `launchctl`. Capture it with `screencapture -l <window id>`. Quit the app when you are done.

Never run Sundial's actions (run, turn off, edit schedule) against the user's real routines to test a change. Use demo mode or a throwaway agent you created and remove afterwards.

## Layout

```
Sundial/
  App/        SundialApp: main window, menu bar extra, settings
  Model/      plist parsing (Agent, Schedule), launchctl output (RuntimeStatus), exit codes, schedule text
  Services/   Shell (process runner), LaunchctlService, PlistStore (read/write + backups), LogReader
  Store/      AgentStore (@Observable state and actions), AgentItem (health), DemoData (DEBUG only)
  Views/      SwiftUI views
  Resources/  Sundial.icon (Icon Composer, layered Liquid Glass icon)
SundialTests/ Swift Testing tests and snapshot tests
skills/       agent skills for people who use Sundial (installable with `npx skills`)
design/       source for the icon layers
```

## Conventions

- **Concurrency**: Swift 6 language mode, complete strict concurrency, main actor as the default isolation. Models and services are `nonisolated` and `Sendable`. Anything that runs a process or reads a file is an `@concurrent` function, so it never blocks the main actor.
- **State**: one `@Observable` store. Views read it; actions go through it.
- **launchctl**: always through `LaunchctlService`, never with ad hoc `Process` calls in views. Use `bootstrap`/`bootout`/`enable`/`disable`/`kickstart`, not the legacy `load`/`unload`.
- **Plists**: `PlistStore.save` changes only the trigger keys and backs up the old file first. Keep it that way; never rewrite keys the user did not edit.
- **Design**: the app should look like Apple made it.
  - System components first: `Form` with `.formStyle(.grouped)`, `LabeledContent`, `NavigationSplitView`, `ContentUnavailableView`, SF Symbols.
  - Title Case for titles and buttons ("Edit Schedule…", "Run Now"), sentence case for descriptions and toggles.
  - An ellipsis (…) on any button that opens a sheet or asks for more input.
  - Typographic quotes in UI strings (’ “ ”).
  - Motion: `.smooth` springs, `contentTransition` for changing text and numbers, `symbolEffect` for symbols. Nothing that moves on its own except a running routine's spinner.
  - Status never relies on colour alone: every coloured state also has a symbol and text.
- **No emojis** anywhere: UI, code, comments, commits.
- **Language**: UI, code, comments and docs in English.
- **Tests**: Swift Testing (`@Test`, `#expect`). Parsing and plist editing need unit tests; views get snapshot tests.

## Releases

Updates reach users through [Sparkle](https://sparkle-project.org). To ship a version:

1. Merge everything into `main` and check that CI passes.
2. Tag and push: `git tag v1.2.0 && git push origin v1.2.0`.
3. The `Release` workflow builds a universal app, zips it, signs the zip with the EdDSA key in the `SPARKLE_PRIVATE_KEY` secret, writes `appcast.xml`, and publishes a GitHub release with both files. Release notes come from GitHub's generated notes.

Installed copies read `releases/latest/download/appcast.xml` once a day. The public key is `SUPublicEDKey` in `project.yml`. Never change it: copies already installed would reject every later update. The private key lives in the maintainer's login Keychain (account `sundial`) and in the repository secret; it never goes in the repo.

`CFBundleVersion` is the workflow run number, so it always grows. `MARKETING_VERSION` comes from the tag.

The app is signed ad hoc and not notarized. When a Developer ID is available, add signing and `notarytool` to the workflow before the Package step.

## Commits

Conventional Commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`…), in English, imperative mood.
