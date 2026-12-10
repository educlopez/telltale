<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Telltale app icon: a glowing ribbon trailing through a dark glass pill, on an amber gradient">
</p>

<h1 align="center">Telltale</h1>

<p align="center">The telltale signs of everything running on your Mac.<br><a href="https://telltale.educalvolopez.com">telltale.educalvolopez.com</a></p>

<p align="center">
  <img src="docs/images/window.png" alt="Telltale's main window. The sidebar lists routines with their next run; the detail shows a failed routine, its exit code explained, its schedule and its files.">
</p>

Your Mac runs scheduled jobs through launchd: backups, syncs, scripts you set up once and forgot about. launchd keeps them in plist files and reports on them through `launchctl`, which tells you almost nothing unless you already know what to ask. Telltale puts all of it in one window.

## Features

- **Today.** Every run your routines and cron jobs have today on one timeline, one lane each, with a sun that moves along with the time.
- **Every routine in one list.** Your own scripts first. Routines that apps and Homebrew install are one checkbox away.
- **Health at a glance.** Running, OK, failed, broken or off, each with its own symbol. Failures show the exit code in plain English: "launchd cannot start the program (EX_CONFIG). Usually a path that no longer exists."
- **When it runs, in words.** "Weekdays at 8:00", the next three runs, and when it last wrote to its log.
- **Logs.** The output and error logs, tailed and refreshed as the routine writes to them.
- **Actions.** Run now, stop, and turn on or off. A routine you turn off stays off after a restart.
- **Edit the schedule without touching XML.** Pick times and days, an interval, or "at login". Telltale changes only the schedule keys, backs up the old plist, and reloads the routine.
- **New routines.** File > New Routine… (⌘N) creates one from a name, a script, app or command, and a schedule, with a preview of the next runs. Telltale writes the plist to `~/Library/LaunchAgents`, sends its output to `~/Library/Logs/Telltale/`, and loads it. Delete Routine… unloads one of your routines and moves its plist to the Trash.
- **Run history.** launchd forgets every run, so Telltale remembers them: a 14-day strip and the latest runs with their result and duration.
- **Cron jobs.** The jobs in your crontab, with their schedule in words and their next runs. Read-only.
- **Login items.** The apps that open at login and the items allowed in the background, the same list System Settings shows. Read-only, and only read when you ask.
- **System routines.** Agents and daemons in `/Library`, read-only, behind a setting.
- **Running Now.** The dev servers, headless browsers and long jobs that you and your coding agents started and forgot: the port, the kind of server (Vite, Next.js, Python `http.server`, Rails, Postgres, Docker…), the project folder, how long it has been up, its CPU, and who started it (Claude Code, Codex, Grok Build, Gemini CLI, Grok Build CLI, a terminal or a routine). What a session left behind comes first, marked “Left behind”: a server or job whose terminal or agent has exited, or a stuck `rg … | head` whose shell is gone. Processes that share a project folder show as one row you can expand and stop together. Telemetry flushers, MCP servers, language servers and tool daemons go under a collapsed Other Processes group, and Hide remembers anything else you don’t want to see. Stop sends SIGTERM and offers Force Stop if it is still there after 5 seconds. The sidebar badge counts only what was left behind and headless browsers worth a look. A headless browser left up for half an hour, or one that keeps the display awake, puts a warning on the menu bar icon.
- **Your colour.** A glass window with the content floating on it (or Classic, opaque), duotone icons, and the real logo of the tool each routine or server runs. Pick an accent in Settings > Interface: the icons, the window and the Dock icon follow it, and it is adjusted to keep 3:1 contrast in light and dark.
- **Agent footprint.** What your coding agents set up on the Mac, one sidebar row per agent found on disk: Claude Code, Codex, Grok Build (formerly Cursor), Gemini CLI, OpenCode, Grok Build CLI, Devin Desktop (formerly Windsurf), and the skills shared through `npx skills` in `~/.agents`. Each one lists its MCP servers (command or URL, transport, and the names of its environment variables and headers, never their values), hooks (event, matcher and command), plugins, skills (with the description from `SKILL.md`), subagents, commands, rules and instruction files, with where each is defined, when it last changed, and Reveal in Finder. Read-only.
- **Worktrees.** The git worktrees in your code folders (`~/Developer` by default), with their repository, branch, last commit, whether they have changes, whether the branch is merged or still on the remote, and their size on disk. Worktrees that are clean with a merged or deleted branch, untouched for 14 days, or made by an agent session are marked “Probably left over”, and the total you could reclaim shows at the top. Remove Worktree… runs `git worktree remove` and `git worktree prune`, only for a worktree with no changes, after a confirmation that names its path, branch and size.
- **Shell startup.** The lines tools added to `~/.zshrc`, `~/.zprofile`, `~/.bashrc` and the rest, and to the files they source: PATH changes, `eval "$(… init …)"`, source lines, aliases and variables, with the tool that added them when the line says so (bun, nvm, Homebrew, mise, rtk, Claude Code…). Values that look like keys, tokens or passwords are hidden. Read-only, with Open in Editor.
- **Activity.** A timeline of what changed: a routine added, removed, turned off or rescheduled, a cron job or login item added, an MCP server, hook, skill or plugin that appeared or went away, a worktree created or removed, and the lines added to or removed from a shell file. Optional notifications for new hooks, routines and MCP servers.
- **Menu bar.** Today's timeline and your routines at a glance, with a warning when one needs attention, and a notification when one fails. A “Running now” line counts servers, headless browsers and long jobs, and lines for today's changes and left-over worktrees open their sections.

<p align="center">
  <img src="docs/images/menu-bar.png" width="320" alt="The menu bar panel listing routines, one failed, with their next run times">
  &nbsp;&nbsp;
  <img src="docs/images/schedule-editor.png" width="380" alt="The schedule editor: a time with weekday buttons, Monday to Friday selected, and a preview of the next runs">
</p>

<p align="center">
  <img src="docs/images/worktrees.png" alt="Worktrees: 1.8 GB reclaimable, an agent worktree with its branch merged and a worktree whose branch was deleted upstream marked as probably left over, and two worktrees in use, one with four changes">
</p>

<p align="center">
  <img src="docs/images/agents.png" width="49%" alt="Claude Code's footprint: three MCP servers, two hooks, a plugin, twelve skills, a subagent and CLAUDE.md">
  <img src="docs/images/activity.png" width="49%" alt="Activity: a hook and a worktree added today, lines added to and removed from ~/.zshrc yesterday, and older changes by day">
</p>

## Install

Requires macOS 26 or later, on Apple silicon or Intel.

1. Download `Telltale-<version>.zip` from the [latest release](https://github.com/educlopez/telltale/releases/latest) and unzip it.
2. In Finder, drag **Telltale** into your Applications folder, then open it from there. Opening it straight from Downloads, or moving it with `mv` in Terminal, makes macOS run it from a read-only copy, and updates then fail with "Telltale can’t be updated if it’s running from the location it was downloaded to". If that happens, quit Telltale and drag it into Applications with Finder again.
3. Telltale isn't notarized by Apple yet, so the first time macOS says it can't check it for malicious software. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Telltale. You only do this once.

To start Telltale at login, turn on **Open at login** in Settings (⌘,).

### Updates

Telltale checks for a new version once a day and asks before installing it. Updates are signed, and Telltale only installs one whose signature matches the key built into your copy. To check by hand, choose **Telltale → Check for Updates…** or use the item in the menu bar panel.

### Build from source

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/educlopez/telltale.git
cd telltale
./scripts/install.sh
```

The script builds a Release copy, installs it in `~/Applications` and opens it.

## How it works

- It reads every plist in `~/Library/LaunchAgents` and asks `launchctl print gui/<uid>/<label>` for each job's state, run count and last exit code. It checks again every 30 seconds.
- launchd does not record when a job last ran. "Last Activity" is the newest modification time of the routine's log files, which matches the last run for any routine that logs.
- Actions use the current `launchctl` verbs: `kickstart -k` to run now, `enable`/`disable` together with `bootstrap`/`bootout` to turn a routine on or off, and `bootout` plus `bootstrap` to reload it after a schedule change.
- Before it changes a schedule, Telltale copies the plist to `~/Library/Application Support/Telltale/Backups/`.
- New routines get the label `com.<your short user name>.<name>`, which you can change. A command runs with `/bin/zsh -lc`; a script that is not executable runs with `/bin/zsh -l`; an app opens with `open -W`. Telltale never overwrites an existing plist.
- Run history: each poll compares a routine's run count, last exit status and running state with the previous poll and records a run when one changed. launchd also writes "exited due to exit(N), ran for N ms" to the unified log for every job in your session, readable without administrator rights, so Telltale reads `log show` every 15 minutes to fill in exact times and runs that happened while it was closed. The log rotates within hours to a few days, so older gaps stay gaps. History lives in `~/Library/Application Support/Telltale/History/`, one JSON file per routine, up to 200 runs each.
- Cron jobs come from `crontab -l`. Telltale understands five-field lines (ranges, steps, lists, `mon-fri` style names, and cron's rule that a day matches either day field when both are set) and `@reboot`, `@hourly`, `@daily`, `@weekly`, `@monthly` and `@yearly`.
- Login items come from `sfltool dumpbtm`, the list System Settings shows. macOS asks for your administrator password before sharing it, so Telltale reads it only when you click Show Login Items.
- Running Now runs one `ps -A` and one `lsof -nP -iTCP -sTCP:LISTEN -Fpcn` per refresh, every 30 seconds, or every 10 while the section is open. Working folders, executables and start times come from the kernel through libproc, with no extra process. `pmset -g assertions` runs only when a headless browser is up, to see which one keeps the display awake. “Who started it” is the first ancestor Telltale recognizes: an agent CLI, a terminal app, or one of your routines by its pid. When walking up reaches launchd without meeting any of those, or an app, the session that started the process has ended, and Telltale marks it “Left behind”. Hide remembers a process by its kind, its command with the numbers blanked out (ports, pids) and its folder, so the same server started again stays hidden.
- Agent footprint reads files only, every 5 minutes: `~/.claude.json` (global and per-project MCP servers), `~/.claude/settings.json` and `settings.local.json` (hooks, permission rules, enabled plugins), each known project's `.claude/settings*.json`, `.mcp.json` and `CLAUDE.md`, `~/.claude/plugins/installed_plugins.json`, `~/.claude/skills`, `agents` and `commands`; `~/.codex/config.toml` (`[mcp_servers.*]`, `[plugins.*]`, the model) and `hooks.json`; `~/.cursor/mcp.json`, `hooks.json`, `skills` and `rules`; `~/.gemini/settings.json`; `~/.config/opencode/opencode.json`; `~/.grok/config.toml`; `~/.codeium/windsurf/mcp_config.json`; and `~/.agents/skills` with `.skill-lock.json`. Environment and header values in MCP configs are dropped as they are read; arguments, URLs and hook commands are shown with anything secret-looking replaced by “••••”.
- Worktrees: every 15 minutes, Telltale walks the code folders up to four levels deep (skipping hidden folders, `node_modules`, `Library` and build folders), runs `git worktree list --porcelain` in each repository, and for each linked worktree `git status --porcelain --untracked-files=all --ignored=matching` (overriding `status.showUntrackedFiles`) and `git log -1`. Ignored files outside rebuildable folders (`node_modules`, `.next`, `dist`…), such as a `.env`, count as something to lose. A detached worktree is offered for removal only when a branch or tag holds its commit. Merged means `git branch --merged` against `origin/HEAD` (or `main`/`master`); deleted upstream means its upstream is `[gone]`. Git runs with `GIT_OPTIONAL_LOCKS=0`, so a scan never takes a lock. Sizes come from `du -sk`, two at a time, and are kept until the next launch.
- Activity: after each check Telltale fingerprints every source (names and hashes, never values) and compares it with the last fingerprint in `~/Library/Application Support/Telltale/Activity/`. The first time it records a baseline and one “Telltale started watching” event. Changes are dated with the file's modification time when there is one. Up to 2,000 events are kept.
- Stop checks again, right before it sends the signal, that the process is still the same one (same pid and start time), that you own it, and that it is not root, part of macOS, an agent CLI, a terminal, Telltale or one of Telltale’s parents. It asks for confirmation the first time for each process.

<p align="center">
  <img src="docs/images/running-now.png" alt="Running Now: a Python http.server left behind for two days first, a Next.js server on port 3000 started from Terminal, the shop project grouping a Vite server and an API started by Claude Code, and a Playwright browser that keeps the display awake">
</p>

Telltale is not sandboxed: it has to read `~/Library/LaunchAgents`, agent settings in your home folder and your repositories, and run `/bin/launchctl` and `git`. The only network request it makes is the daily update check, which downloads `appcast.xml` from this repository's releases; you can turn it off in Settings.

## Limits

- Telltale manages only your own agents. System agents and daemons in `/Library`, cron jobs and login items are shown, never changed. Daemons show their plist only.
- Routines installed by apps are read-only; their app manages them.
- History covers runs Telltale saw or that are still in the unified log. A job that starts and finishes between two polls has no exact time unless the log has it.
- Schedules that use a day of the month can be viewed, but the editor saves weekday and time rules only.
- Agent footprint knows the config files listed above. An agent that keeps its settings elsewhere, or a project Claude Code has never opened, is not shown. Squash merges don’t count as merged until the remote branch is deleted and fetched.
- Activity notices changes when Telltale is running; what changed and changed back while it was closed is not seen. Shell files list added and removed lines only for the lines Telltale shows.
- Running Now lists only your own processes, and stops only those. A server an app runs for itself (AirPlay, Spotify, Raycast) is left out. Once a session has ended, Telltale can’t tell which agent or terminal it was, so a left-behind process names no starter. A daemon you start on purpose and detach (a database without a launchd routine, a background server) also shows as left behind; Hide it once. Telemetry, MCP and language servers are recognized from their command line, so an unusual one may show up as a server or job. Long jobs are the commands a shell started; a job a tool runs some other way may not appear.

## For agents

This repo ships an agent skill, [`launchd-routines`](skills/launchd-routines/SKILL.md), that teaches coding agents to create, debug and reschedule launchd agents the way Telltale expects them: labels that read well, log paths set, and checks after loading. Install it with:

```sh
npx skills add educlopez/telltale
```

If you work on Telltale itself with an agent, [AGENTS.md](AGENTS.md) has the build commands and conventions.

## Develop

```sh
xcodegen generate
open Telltale.xcodeproj
```

Run the Debug build with `--demo` to see sample routines instead of your own. See [AGENTS.md](AGENTS.md) for the tests, the snapshot tests and the code layout.

## License

[MIT](LICENSE)
