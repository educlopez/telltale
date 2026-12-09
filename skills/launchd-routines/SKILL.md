---
name: launchd-routines
description: >-
  Create, inspect, fix, reschedule and remove macOS launchd agents (the plists in ~/Library/LaunchAgents) so they run reliably and show up clearly in Telltale. Use whenever the task is to run a script on a schedule on a Mac, set up a cron-like job, check why a scheduled job did not run, read its logs, change when it runs, or clean one up. Triggers on: launchd, LaunchAgent, launchctl, plist, cron on macOS, run every day at, schedule a script, scheduled job, background job, exit code 78, EX_CONFIG, Telltale.
metadata:
  category: Developer tools
  summary: "Create, debug and manage launchd agents on macOS, the way Telltale expects them."
  type: workflow
version: "1.0.0"
---

# launchd routines

A routine is a launchd agent: a plist in `~/Library/LaunchAgents` that tells launchd what to run and when. Telltale reads those plists and `launchctl`, so everything here also works without the app; the app only makes the result visible.

## Create a routine

1. **Write the script first** and run it by hand until it works. launchd runs it with almost no environment: `PATH` is `/usr/bin:/bin:/usr/sbin:/sbin`, there is no shell profile, and the working directory is `/`. Use absolute paths, or set `PATH` in the plist (step 3).
2. **Pick a label** in reverse-DNS form that names the job: `com.<you>.<what-it-does>`, for example `com.jane.backup-photos`. Telltale shows the last part as the routine's name ("Backup photos"), so make it readable, with hyphens between words.
3. **Write the plist** at `~/Library/LaunchAgents/<label>.plist`:

   ```xml
   <?xml version="1.0" encoding="UTF-8"?>
   <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
   <plist version="1.0">
   <dict>
       <key>Label</key>
       <string>com.jane.backup-photos</string>
       <key>ProgramArguments</key>
       <array>
           <string>/bin/zsh</string>
           <string>-l</string>
           <string>/Users/jane/bin/backup-photos.sh</string>
       </array>
       <key>StartCalendarInterval</key>
       <dict>
           <key>Hour</key>
           <integer>3</integer>
           <key>Minute</key>
           <integer>0</integer>
       </dict>
       <key>StandardOutPath</key>
       <string>/Users/jane/Library/Logs/backup-photos.log</string>
       <key>StandardErrorPath</key>
       <string>/Users/jane/Library/Logs/backup-photos.err</string>
   </dict>
   </plist>
   ```

   - **Always set `StandardOutPath` and `StandardErrorPath`.** Without them the output is lost, and Telltale has no log to show and no "last activity" time. Put them in `~/Library/Logs/`.
   - `zsh -l` loads the login profile, so Homebrew tools are on `PATH`. Without `-l`, add an `EnvironmentVariables` dict with `PATH`.
   - Paths must be absolute. launchd does not expand `~` or `$HOME`.
4. **Check the plist:** `plutil -lint ~/Library/LaunchAgents/<label>.plist` must print `OK`.
5. **Load it:** `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/<label>.plist`.
6. **Run it once now and read the result:** `launchctl kickstart -k gui/$(id -u)/<label>`, wait for it to finish, then `launchctl print gui/$(id -u)/<label> | grep "last exit code"`. It must be `0`. Read the error log if it is not.

## Schedules

| Want | Keys |
|---|---|
| Every day at 08:00 | `StartCalendarInterval` = `{Hour: 8, Minute: 0}` |
| Weekdays at 08:00 | `StartCalendarInterval` = array of five dicts, `Weekday` 1 to 5 |
| Sundays at 10:00 | `{Weekday: 0, Hour: 10, Minute: 0}` (0 and 7 are both Sunday) |
| Twice a day | array: `{Hour: 8, Minute: 0}`, `{Hour: 20, Minute: 0}` |
| Every 15 minutes | `StartInterval` = `900` (seconds, counted from when the job loads) |
| At login | `RunAtLoad` = `true` |
| Keep running, restart if it dies | `KeepAlive` = `true` |

- A key you leave out is a wildcard. `{Hour: 8}` with no `Minute` runs **every minute from 08:00 to 08:59**. Always set `Minute`.
- If the Mac is asleep at the scheduled time, launchd runs the job once when it wakes. If it is shut down, the run is skipped.
- To change a schedule, edit the plist, then reload: `launchctl bootout gui/$(id -u)/<label>` and `launchctl bootstrap gui/$(id -u) <plist>`. Telltale's "Edit Schedule" does this and keeps a backup of the old plist.

## Diagnose a routine

Start with `launchctl print gui/$(id -u)/<label>`. Read these lines:

| Line | Meaning |
|---|---|
| `Could not find service` | Not loaded. Bootstrap it. |
| `state = running` | Running now. |
| `runs = N` | Times it started since login. 0 means it has never fired. |
| `last exit code = 0` | The last run succeeded. |
| `last exit code = 78: EX_CONFIG` | launchd could not start the program. Almost always a path in `ProgramArguments` that does not exist. |
| `last exit code = 126` | The script is not executable: `chmod +x`. |
| `last exit code = 127` | A command was not found: a `PATH` problem (see "Create", step 1). |
| `last terminating signal = Killed: 9` | Killed, usually a timeout or memory. |

Then read the error log named in `StandardErrorPath`. Check that the program exists: `ls -l <path>`.

`launchctl print-disabled gui/$(id -u)` lists routines turned off with `launchctl disable`; those stay off after a restart until `launchctl enable`.

## Turn off, turn on, remove

- Off, and stays off after a restart: `launchctl disable gui/$(id -u)/<label>` then `launchctl bootout gui/$(id -u)/<label>`.
- On again: `launchctl enable gui/$(id -u)/<label>` then `launchctl bootstrap gui/$(id -u) <plist>`.
- Remove for good: turn it off, then delete the plist. Look at the plist before deleting it, and only delete routines the user created or asked to remove. Never touch agents that belong to apps (their program lives inside a `.app`); remove those by uninstalling the app.

## Rules

- Never edit or remove an agent you did not create without asking the user first.
- Never print the contents of a plist's `EnvironmentVariables`; they often hold tokens.
- Prefer `bootstrap`/`bootout` over the legacy `load`/`unload`. Both work, but the legacy commands hide errors.
- A job that runs a headless browser or another long process needs its own time limit inside the script; launchd has none.
