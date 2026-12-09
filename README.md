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
- **Menu bar.** Today's timeline and your routines at a glance, with a warning when one needs attention, and a notification when one fails.

<p align="center">
  <img src="docs/images/menu-bar.png" width="320" alt="The menu bar panel listing routines, one failed, with their next run times">
  &nbsp;&nbsp;
  <img src="docs/images/schedule-editor.png" width="380" alt="The schedule editor: a time with weekday buttons, Monday to Friday selected, and a preview of the next runs">
</p>

## Install

Requires macOS 26 or later, on Apple silicon or Intel.

1. Download `Telltale-<version>.zip` from the [latest release](https://github.com/educlopez/telltale/releases/latest) and unzip it.
2. Move **Telltale** to your Applications folder and open it.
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

Telltale is not sandboxed: it has to read `~/Library/LaunchAgents` and run `/bin/launchctl`. The only network request it makes is the daily update check, which downloads `appcast.xml` from this repository's releases; you can turn it off in Settings.

## Limits

- Telltale manages only your own agents. System agents and daemons in `/Library`, cron jobs and login items are shown, never changed. Daemons show their plist only.
- Routines installed by apps are read-only; their app manages them.
- History covers runs Telltale saw or that are still in the unified log. A job that starts and finishes between two polls has no exact time unless the log has it.
- Schedules that use a day of the month can be viewed, but the editor saves weekday and time rules only.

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
