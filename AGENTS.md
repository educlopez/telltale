# AGENTS.md

Guidance for coding agents working on Telltale, a native macOS app (SwiftUI) that shows and manages the launchd agents in `~/Library/LaunchAgents`.

## Build and test

```sh
xcodegen generate     # after adding, removing or renaming any file; the .xcodeproj is generated and not committed
xcodebuild -project Telltale.xcodeproj -scheme Telltale -derivedDataPath build \
  -destination 'platform=macOS,arch=arm64' test
./scripts/install.sh  # Release build into ~/Applications/Telltale.app
```

Requirements: macOS 26 or later, Xcode 26 or later, XcodeGen (`brew install xcodegen`).

A change is done when the build has no errors and no warnings, and every test passes. For any UI change, also look at it:

- **Snapshot tests**: `mkdir -p /tmp/telltale-snapshots`, run the tests, then read the PNGs written there. They render with sample data from `DemoData`.
- **The real window**: run the Debug build with `--demo` (`open build/Build/Products/Debug/Telltale.app --args --demo`). Demo mode shows sample routines and never calls `launchctl`. Capture it with `screencapture -l <window id>`. Quit the app when you are done.

Never run Telltale's actions (run, turn off, edit schedule) against the user's real routines to test a change. Use demo mode or a throwaway agent you created and remove afterwards.

## Layout

```
Telltale/
  App/        TelltaleApp: main window, menu bar extra, settings
  Model/      plist parsing (Agent, Schedule), launchctl output (RuntimeStatus), exit codes, schedule text
  Services/   Shell (process runner), LaunchctlService, PlistStore (read/write + backups), LogReader
  Store/      AgentStore (@Observable state and actions), AgentItem (health), DemoData (DEBUG only)
  Views/      SwiftUI views
  Resources/  Telltale.icon (Icon Composer, layered Liquid Glass icon)
TelltaleTests/ Swift Testing tests and snapshot tests
skills/       agent skills for people who use Telltale (installable with `npx skills`)
site/         the landing page (Astro, pnpm), deployed by Vercel to telltale.educalvolopez.com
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

## Landing page

`site/` is an Astro site. `cd site && pnpm install && pnpm dev`. Vercel builds it on every push to `main` that touches `site/` (the project's ignored-build step is `git diff --quiet HEAD^ HEAD -- :/site`).

When the app's UI changes, refresh the screenshots in `site/public/images/` and `docs/images/` from demo mode, so the page and the README match the app. Icons on the page come from the Nucleo library (`site/src/components/Icon.astro`); add new ones there, never emojis.

## Releases

Updates reach users through [Sparkle](https://sparkle-project.org). Every release shows an update prompt on every installed copy, so each one must be worth that interruption.

### When to release

Agents decide when to release; no one has to ask. After merging into `main`, list what is unreleased:

```sh
git log --oneline "$(git describe --tags --abbrev=0)"..HEAD
```

Release when that list contains a change a user would notice:

| Unreleased commits include | Release | Example |
|---|---|---|
| A `fix:` for a bug users can hit | Patch, right away | `v1.0.1` |
| A `feat:`, or a visible UI change | Minor | `v1.1.0` |
| A breaking change: higher minimum macOS, removed feature, settings or data no longer read | Major | `v2.0.0` |

Do not release when the list holds only `docs:`, `test:`, `ci:`, `chore:` or `refactor:` commits with no visible effect. Leave them for the next release.

- Release at most once a day. Wait to batch changes in progress, unless the release fixes a crash, data loss, or a routine that Telltale breaks.
- Do not release work that is half done or hidden behind a flag.
- The version follows the highest row that applies. A tag is never reused: a broken release is fixed with a new patch, never by deleting or moving the tag.

### How to release

1. Make sure CI passed on the commit you are about to tag: `gh run list --branch main --limit 1`.
2. Build and run the tests locally, and look at any changed UI in demo mode (see "Build and test").
3. Tag the commit with an annotated tag and push it: `git tag -a v1.2.0 -m "Telltale 1.2.0" && git push origin v1.2.0`.
4. Watch the workflow until it ends: `gh run watch <run id> --exit-status`.
5. Check the result: the release has `Telltale-<version>.zip` and `appcast.xml`, and `curl -sL https://github.com/educlopez/telltale/releases/latest/download/appcast.xml` shows the new `shortVersionString`.
6. Tell the maintainer which version went out and the one-line reason.

The `Release` workflow builds a universal app, zips it, signs the zip with the EdDSA key in the `SPARKLE_PRIVATE_KEY` secret, writes `appcast.xml`, and publishes a GitHub release with both files. Release notes come from GitHub's generated notes, built from the commit messages, so write commit subjects a user can read.

Installed copies read `releases/latest/download/appcast.xml` once a day. The public key is `SUPublicEDKey` in `project.yml`. Never change it: copies already installed would reject every later update. The private key lives in the maintainer's login Keychain (account `sundial`, from before the rename) and in the repository secret; it never goes in the repo.

`CFBundleVersion` is the workflow run number, so it always grows. `MARKETING_VERSION` comes from the tag.

The app is signed ad hoc and not notarized. When a Developer ID is available, add signing and `notarytool` to the workflow before the Package step.

## Commits

Conventional Commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`…), in English, imperative mood.
