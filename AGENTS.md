# AGENTS.md

Guidance for coding agents working on Telltale, a native macOS app (SwiftUI) that shows and manages the launchd agents in `~/Library/LaunchAgents`, and shows (read-only) cron jobs, login items and the system agents and daemons in `/Library`. Running Now lists the dev servers, headless browsers and long jobs the user and their coding agents left running, and can stop them. Agents, Worktrees, Shell Startup and Activity show what coding agents set up on the Mac (MCP servers, hooks, skills, plugins, worktrees, shell lines) and what changed when.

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
- **The real window**: run the Debug build with `--demo` (`open -n build/Build/Products/Debug/Telltale.app --args --demo`; `-n` starts a new copy even when an installed Telltale is running). Demo mode shows sample routines, history, cron jobs, login items, system routines, Running Now items, agents, worktrees, shell lines and a week of activity. It never calls `launchctl`, never reads the real crontab, login items or `/Library`, never lists or signals real processes, never reads agent configs, shell files or repositories, and never writes the activity log; New Routine, Delete Routine, Stop and Remove Worktree only change the list in memory. Capture it with `screencapture -l <window id>`. Quit the app when you are done (kill your own PID, not the user's copy). Demo mode shares the user's defaults (`com.educlopez.telltale`): put back `selection` and any setting you changed.

Never run Telltale's actions (run, turn off, edit schedule, create, delete) against the user's real routines to test a change. Do not run state-changing `launchctl` commands (bootstrap, bootout, enable, disable, kickstart, kill) or write to `~/Library/LaunchAgents`, `/Library` or the crontab. Verify write paths with unit tests that write into a temporary directory (`PlistStore(directory:)`, `HistoryStore(directory:)`, `PlistStore.moveToTrash(_:using:)`), and in demo mode.

Never use Running Now's Stop, or `kill`, on a process you did not start yourself: not the user's dev servers, browsers, agent-browser sessions, Claude sessions or apps. Test the parsers and the safety guard with fixture text (`RunningNowTests`). To test Stop for real, start your own throwaway process, as `LiveIntegrationTests` does (its own `python3 -m http.server` on a free port, its own `sh` that ignores SIGTERM), check the port is free first, and make sure nothing of yours is left running. The live suite only runs when `/tmp/telltale-live` exists; run a single test with `-only-testing:'TelltaleTests/LiveIntegrationTests/stopsItsOwnServerFromRunningNow()'`, because the suite also creates a launchd routine and reads login items.

Never write to an agent's config (`~/.claude*`, `~/.codex`, `~/.cursor`, `~/.gemini`, `~/.agents`…), a shell startup file, or a real worktree. Remove Worktree is the only write in those sections: test it with `LiveIntegrationTests/removesItsOwnWorktree()`, which makes its own repository under the temporary folder, and never on the user's worktrees, including the ones under `.claude/worktrees` (an agent may be running in one). When you inspect real configs, print key names and counts only, never values. While the app hosts the unit tests it does not poll (`AgentStore.isHostingTests`), so a test run never writes the user's activity log; live tests pass their own `ActivityStore(directory:)`.

## Layout

```
Telltale/
  App/        TelltaleApp: main window, menu bar extra, settings; NotificationRouter (clicks on notifications)
  Model/      plist parsing (Agent, Schedule), launchctl output (RuntimeStatus), exit codes, schedule text,
              RoutineDraft (new routine plists, labels), RunHistory (run records, transitions, cap),
              Cron (crontab parser and schedule), BackgroundItem (sfltool dumpbtm parser),
              ProcessTable (ps parser, process tree), RunningNow (lsof and pmset parsers, starter attribution,
              server kinds, headless detection), RunningNowList (RunningItem, RunningSnapshot, HelperRole,
              project groups, ProcessGuard, RunningNowBuilder with left-behind detection),
              Footprint (FootprintItem, AgentTool, MCP/hooks/plugins/skill-lock parsers, Frontmatter, TOMLParser),
              Redaction, Worktrees (porcelain and upstream parsers, left-over rules), ShellStartup (line classifier,
              tool attribution, sourced paths), Activity (prints, ActivityDiff, events, cap), SectionID
  Services/   Shell (process runner), LaunchctlService, PlistStore (read/write/create/trash + backups), LogReader,
              HistoryStore (actor, JSON per label), SystemLogHistory (launchd exits from `log show`),
              ReadOnlySources (crontab, login items, /Library agents and daemons),
              ProcessScanner (ps + lsof + libproc, ProcessSignaller for Stop),
              FootprintScanner (agent configs), WorktreeScanner (repo discovery, git, du, remove),
              ShellStartupReader, ActivityStore (actor, one activity.json written atomically)
  Store/      AgentStore (@Observable state and actions), AgentItem (health), DemoData and DemoFootprint (DEBUG only)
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
- **Plists**: `PlistStore.save` changes only the trigger keys and backs up the old file first. Keep it that way; never rewrite keys the user did not edit. `PlistStore.create` refuses to overwrite a file, and `moveToTrash` only touches plists directly inside its own folder. `PlistStore.apply(_:to:)` is the one place that writes schedule keys.
- **Read-only sources**: cron jobs, login items and `/Library` routines are never changed. Login items are read only when the user clicks Show Login Items, never at launch or by themselves: `sfltool dumpbtm` asks for an administrator password.
- **Running Now**: one `ps -A` and one `lsof` per refresh, run with `LC_ALL=C` so `%cpu` parses; `pmset` only when a headless browser is up. Per-process facts (cwd, executable, start time) come from libproc, never from more processes. `RunningNowBuilder` is pure and takes everything it reads as input, so it is tested with fixture text. Every signal goes through `ProcessSignaller`, which checks again, right before `kill`, that the pid still has the same start time, belongs to the user, is not root, and is not Telltale or one of its parents; `ProcessGuard.canSignal` also refuses macOS's own processes, agent CLIs and terminals. Never add a path that signals a process without both checks. The point of the section is what an agent forgot: “Left behind” (the walk up reaches launchd without an agent, terminal, routine or app) sorts first and is what the sidebar badge counts, with flagged headless browsers. Helpers (`HelperRole`: telemetry, MCP, language servers, editor helpers, tool daemons) go to Other Processes and are never counted. A pipe tool (`rg`, `head`…) under a live agent is not a job. Hidden items are keyed by `RunningItem.hideKey` in the `hiddenRunning` default; demo mode shares it, so put it back if you hide something while testing.
- **Agent footprint**: `FootprintScanner` only reads files; every parser is pure and tested with fixture text. Secret values never enter the model: MCP `env` and `headers` keep their keys only, and every command, argument and URL goes through `Redaction` before it is stored. `FootprintItem.fingerprint` is what the activity log hashes, so it must never contain a value either. Scans run every 5 minutes, off the main actor.
- **Worktrees**: git runs through `WorktreeScanner` with `GIT_OPTIONAL_LOCKS=0`. Discovery is depth-limited (4) and skips hidden, dependency and build folders. `WorktreeScanner.remove` checks again that the path is a linked worktree of that repository (not the main one) and has no changes, then runs `git worktree remove` and `git worktree prune`. Never add `--force`, and never offer Remove for a dirty, locked or missing worktree.
- **Shell startup**: read-only, one level of `source`. Lines are redacted when classified; a file whose name says it holds secrets has every value hidden.
- **Activity**: `ActivityDiff` is pure (baseline, add, remove, change, on/off, cap). Fingerprints are built and files written inside the `ActivityStore` actor. Login items are recorded only after the user loads them. Notifications for new hooks, routines and MCP servers go through `NotificationRouter` with the event's section as `selection`.
- **AI**: off by default (Settings > AI). Telltale has no model or key: it runs a CLI the user has (`claude`, `codex`, `grok`, `gemini`), found by `AIRunner.detect` in the usual folders and then the login shell. `AICommandLine.arguments` is the one place that builds argv: print mode, prompt on stdin (never argv), no tools or read-only, isolated from the user's settings, an empty temporary folder as cwd, 90 s timeout, terminated on cancel. Everything sent goes through `AIPrompt` and `Redaction` first. Answers are text or proposals; nothing is applied without the user. Unit tests use fake CLIs (shell scripts); the live suite (`LiveAITests`) runs only when `/tmp/telltale-live-ai` exists, and each of its tests is a real AI call.
- **History**: `RunHistory.transition` turns two polls into a run record; `SystemLogHistory` fills in exact times from the unified log every 15 minutes. Writes go through the `HistoryStore` actor, never on the main actor.
- **Design**: the app should look like Apple made it.
  - System components first: `Form` with `.formStyle(.grouped)`, `LabeledContent`, `NavigationSplitView`, `ContentUnavailableView`, SF Symbols.
  - Title Case for titles and buttons ("Edit Schedule…", "Run Now"), sentence case for descriptions and toggles.
  - An ellipsis (…) on any button that opens a sheet or asks for more input.
  - Typographic quotes in UI strings (’ “ ”).
  - Motion: `.smooth` springs, `contentTransition` for changing text and numbers, `symbolEffect` for symbols. Nothing that moves on its own except a running routine's spinner.
  - Status never relies on colour alone: every coloured state also has a symbol and text.
- **No emojis** anywhere: UI, code, comments, commits.
- **Language**: UI, code, comments and docs in English.
- **Tests**: Swift Testing (`@Test`, `#expect`). Parsing and plist editing need unit tests; views get snapshot tests (`SnapshotTests`: schedule editor, New Routine sheet, History section, menu bar, Running Now, Agents, Worktrees, Activity, Shell Startup).

## Icons

- **Tool logos** (`Telltale/Resources/Brands.xcassets`, `ToolBrand+Catalog.swift`) come from Simple Icons (CC0) and Lobe Icons (MIT), see `THIRD_PARTY_NOTICES.md`. Regenerate with `python3 -I scripts/brands.py <simple-icons package> <lobe icons package>`. Keep tool names current (Cursor is Grok Build, Windsurf is Devin Desktop) and check a rename before you ship it.
- **Duotone glyphs** come from Nucleo (`nucleo-ui-fill-duo-18`), licensed to the maintainer and never committed. `NUCLEO_LICENSE_KEY=… python3 -I scripts/nucleo-icons.py` writes them to `Telltale/Resources/Nucleo.xcassets` (git-ignored); the Release workflow does the same with the `NUCLEO_LICENSE_KEY` secret. Without it the app uses SF Symbols, so CI and contributors build as usual. The table in `NucleoGlyph.names` stays under 100 icons, Nucleo's limit for public projects.
- **Accent**: every icon, the now line, the window wash and the Dock icon use the accent from Settings > Interface (`AppAccent`, default orange). `AppAccent.ink` adjusts it to 3:1 contrast with the icon box; red stays for failures only.

## Landing page

`site/` is an Astro site. `cd site && pnpm install && pnpm dev`. Vercel builds it on every push to `main` that touches `site/` (the project's ignored-build step is `git diff --quiet HEAD^ HEAD -- :/site`).

When the app's UI changes, refresh the screenshots in `site/public/images/` and `docs/images/` from demo mode, so the page and the README match the app. Capture with the default orange accent, then restore the user's `accentColor`. Icons on the page come from the Nucleo library (`site/src/components/Icon.astro`); add new ones there, never emojis.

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
3. Tag the commit with an annotated tag and push it: `git tag -a v1.2.0 -m "Telltale 1.2.0" && git push origin v1.2.0`. If the agent's permissions block pushing the tag, give the maintainer the exact command to run.
4. Watch the workflow until it ends: `gh run watch <run id> --exit-status`.
5. Check the result: the release has `Telltale-<version>.zip` and `appcast.xml`, and `curl -sL https://github.com/educlopez/telltale/releases/latest/download/appcast.xml` shows the new `shortVersionString`.
6. Tell the maintainer which version went out and the one-line reason.

The `Release` workflow builds a universal app, zips it, signs the zip with the EdDSA key in the `SPARKLE_PRIVATE_KEY` secret, writes `appcast.xml`, and publishes a GitHub release with both files. Release notes come from GitHub's generated notes, built from the commit messages, so write commit subjects a user can read.

Installed copies read `releases/latest/download/appcast.xml` once a day. The public key is `SUPublicEDKey` in `project.yml`. Never change it: copies already installed would reject every later update. The private key lives in the maintainer's login Keychain (account `sundial`, from before the rename) and in the repository secret; it never goes in the repo.

`CFBundleVersion` is the workflow run number, so it always grows. `MARKETING_VERSION` comes from the tag.

The app is signed ad hoc and not notarized. When a Developer ID is available, add signing and `notarytool` to the workflow before the Package step.

## Commits

Conventional Commits (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`…), in English, imperative mood.
