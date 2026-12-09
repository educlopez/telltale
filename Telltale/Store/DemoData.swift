#if DEBUG
import Foundation

/// Sample routines for screenshots (`--demo`) and snapshot tests. Paths point at files that exist
/// on every Mac, so none of them shows up as broken by accident.
nonisolated enum DemoData {
    static func item(
        _ label: String, program: String = "/bin/zsh", script: String = "/bin/ls",
        triggers: Triggers, code: Int?, runs: Int, minutesAgo: Double?, running: Bool = false, off: Bool = false
    ) -> AgentItem {
        AgentItem(
            definition: AgentDefinition(
                label: label,
                plistURL: URL(fileURLWithPath: "/Library/LaunchAgents/\(label).plist"),
                program: program,
                arguments: program == "/bin/zsh" ? [program, "-l", script] : [program],
                triggers: triggers,
                stdoutPath: "/tmp/\(label).log",
                stderrPath: "/tmp/\(label).err"
            ),
            status: RuntimeStatus(isLoaded: !off, state: running ? "running" : "not running", pid: running ? 4242 : nil, runs: runs, lastExitCode: running ? nil : code),
            isDisabled: off,
            lastActivity: minutesAgo.map { Date.now.addingTimeInterval(-$0 * 60) }
        )
    }

    /// What the New Routine sheet would create, without writing a file or calling launchctl.
    static func item(for draft: RoutineDraft, logDirectory: URL) -> AgentItem {
        let arguments = draft.programArguments()
        let logs = draft.logPaths(in: logDirectory)
        return AgentItem(
            definition: AgentDefinition(
                label: draft.label,
                plistURL: URL(fileURLWithPath: "/Library/LaunchAgents/\(draft.label).plist"),
                program: arguments.first ?? "",
                arguments: arguments,
                triggers: draft.triggers,
                stdoutPath: logs.output,
                stderrPath: logs.errors
            ),
            status: RuntimeStatus(isLoaded: true, state: "not running", runs: 0),
            isDisabled: false,
            lastActivity: nil
        )
    }

    static let items: [AgentItem] = [
        item("com.example.backup-photos", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 3)]), code: 0, runs: 14, minutesAgo: 420),
        item("com.example.download-invoices", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 8), CalendarSlot(minute: 0, hour: 20)], runAtLoad: true), code: 0, runs: 27, minutesAgo: 95),
        item("com.example.tidy-downloads", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 10, weekday: 0)]), code: 1, runs: 3, minutesAgo: 2880),
        item("com.example.sync-notes", triggers: Triggers(interval: 900), code: 0, runs: 112, minutesAgo: 4, running: true),
        item("com.example.calendar-snapshot", triggers: Triggers(calendar: (1...5).map { CalendarSlot(minute: 0, hour: 8, weekday: $0) }), code: 0, runs: 6, minutesAgo: 300),
        item("com.example.weekly-report", triggers: Triggers(calendar: [CalendarSlot(minute: 30, hour: 18, weekday: 5)]), code: nil, runs: 0, minutesAgo: nil, off: true),
        item("com.example.mail-helper", program: "/System/Applications/Mail.app/Contents/MacOS/Mail", triggers: Triggers(runAtLoad: true, keepAlive: true), code: nil, runs: 1, minutesAgo: 600, running: true),
    ]

    // MARK: History

    /// Runs over the last two weeks, at each routine's own times, with a few failures.
    static var history: [String: [RunRecord]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func runs(hours: [Int], days: Int = 14, weekdays: Set<Int>? = nil, failOn: Set<Int> = [], seconds: (Int) -> Double) -> [RunRecord] {
            (0..<days).reversed().flatMap { offset -> [RunRecord] in
                guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return [] }
                if let weekdays, !weekdays.contains(calendar.component(.weekday, from: day) - 1) { return [] }
                return hours.enumerated().compactMap { index, hour in
                    guard let start = calendar.date(bySettingHour: hour, minute: 0, second: 2, of: day), start < .now else { return nil }
                    let length = seconds(offset * 7 + index)
                    let failed = failOn.contains(offset)
                    return RunRecord(start: start, end: start.addingTimeInterval(length), exitCode: failed ? 1 : 0, observedAt: start.addingTimeInterval(length + 12),
                                     source: offset < 1 ? .observed : .systemLog)
                }
            }
        }
        return [
            "com.example.backup-photos": runs(hours: [3]) { 140 + Double($0 % 5) * 18 },
            "com.example.download-invoices": runs(hours: [8, 20], failOn: [6]) { 9 + Double($0 % 4) * 2.5 },
            "com.example.tidy-downloads": runs(hours: [10], weekdays: [0], failOn: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]) { 0.4 + Double($0 % 3) * 0.1 },
            "com.example.calendar-snapshot": runs(hours: [8], weekdays: [1, 2, 3, 4, 5]) { 4 + Double($0 % 3) },
            "com.example.sync-notes": runs(hours: Array(stride(from: 0, through: 23, by: 3)), failOn: [9]) { 21 + Double($0 % 6) * 3 },
        ]
    }

    // MARK: Cron, login items, system routines

    static let crontab = """
    # m h dom mon dow command
    MAILTO=""
    PATH=/usr/local/bin:/usr/bin:/bin
    */30 9-18 * * mon-fri /Users/example/bin/check-inbox.sh
    15 7 * * * cd /Users/example/site && ./publish-drafts.sh
    0 2 1 * * /usr/local/bin/rotate-logs --keep 6
    @reboot /Users/example/bin/mount-backup-disk.sh
    """

    static var cronJobs: [CronJob] { CronParser.parse(crontab) }

    static let backgroundItems: [BackgroundItem] = {
        func item(_ name: String, _ kind: BackgroundItem.Kind, path: String?, enabled: Bool = true, legacy: Bool = false,
                  developer: String? = nil, parent: (name: String, path: String)? = nil) -> BackgroundItem {
            var item = BackgroundItem(id: UUID().uuidString, name: name, kind: kind, isLegacy: legacy, isEnabled: enabled,
                                      identifier: name, parentIdentifier: parent?.name, developer: developer, bundleIdentifier: nil,
                                      path: path, executablePath: nil)
            item.parentName = parent?.name
            item.parentPath = parent?.path
            return item
        }
        let notes = (name: "Notes", path: "/System/Applications/Notes.app")
        let music = (name: "Music", path: "/System/Applications/Music.app")
        return [
            item("Calendar", .app, path: "/System/Applications/Calendar.app", developer: "Apple"),
            item("Notes", .app, path: "/System/Applications/Notes.app", developer: "Apple"),
            item("Reminders", .app, path: "/System/Applications/Reminders.app", developer: "Apple"),
            item("Notes Helper", .loginItem, path: "/System/Applications/Notes.app/Contents/Library/LoginItems/Notes Helper.app", developer: "Apple", parent: notes),
            item("Music", .backgroundTask, path: nil, developer: "Apple", parent: music),
            item("Updater", .agent, path: "/Library/LaunchAgents/com.example.updater.plist", enabled: false, legacy: true, developer: "Example Inc.", parent: music),
            item("bash", .agent, path: "/Users/example/Library/LaunchAgents/com.example.backup-photos.plist", legacy: true),
        ]
    }()

    // MARK: Running Now

    /// Sample servers, a headless browser and a long job. Demo mode never lists or signals real processes.
    static var running: RunningSnapshot {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let start = Int(Date.now.timeIntervalSince1970)
        func item(_ category: RunningItem.Category, pid: Int32, name: String, command: String, directory: String?,
                  minutes: Double, cpu: Double, starter: Starter) -> RunningItem {
            RunningItem(category: category, pid: pid, startTime: start - Int(minutes * 60), name: name, command: command,
                        executable: "/usr/local/bin/\(name)", directory: directory, elapsed: minutes * 60, cpu: cpu,
                        starter: starter, canStop: true)
        }
        var vite = item(.server, pid: 51730, name: "node", command: "node node_modules/.bin/vite", directory: "\(home)/Developer/shop",
                        minutes: 47, cpu: 0.4, starter: .claudeCode)
        vite.ports = [5173]
        vite.kind = .vite
        var next = item(.server, pid: 30001, name: "node", command: "node node_modules/.bin/next dev", directory: "\(home)/Developer/blog",
                        minutes: 190, cpu: 1.2, starter: .terminal("Terminal"))
        next.ports = [3000]
        next.kind = .next
        var browser = item(.browser, pid: 61822, name: "Google Chrome for Testing",
                           command: "Google Chrome for Testing --headless=new --remote-debugging-pipe",
                           directory: "\(home)/Developer/shop", minutes: 124, cpu: 18.6, starter: .claudeCode)
        browser.tool = .playwright
        browser.helperCount = 9
        browser.holdsDisplaySleep = true
        // A second process in the shop folder, so the project shows as one group.
        var api = item(.server, pid: 51744, name: "node", command: "node server/index.js --watch", directory: "\(home)/Developer/shop",
                       minutes: 46, cpu: 0.2, starter: .claudeCode)
        api.ports = [4000]
        api.kind = .node
        // What an agent forgot: its session ended two days ago and the server is still up.
        var preview = item(.server, pid: 20480, name: "Python", command: "Python -m http.server 8000", directory: "\(home)/Developer/landing-preview",
                           minutes: 2 * 24 * 60 + 75, cpu: 0, starter: .unknown)
        preview.ports = [8000]
        preview.kind = .pythonHTTP
        preview.isLeftBehind = true
        let watch = item(.job, pid: 44120, name: "npm", command: "npm run watch", directory: "\(home)/Developer/design-tokens",
                         minutes: 312, cpu: 2.3, starter: .terminal("Ghostty"))
        var pipe = item(.job, pid: 47012, name: "head", command: "head -40", directory: "\(home)/Developer/shop",
                        minutes: 95, cpu: 0, starter: .unknown)
        pipe.isLeftBehind = true
        var telemetry = item(.helper, pid: 38810, name: "node", command: "node next/dist/telemetry/detached-flush.js dev",
                             directory: "\(home)/Developer/blog", minutes: 3 * 24 * 60, cpu: 0, starter: .unknown)
        telemetry.helperRole = .telemetry
        telemetry.ports = [25001]
        telemetry.isLeftBehind = true
        var mcp = item(.helper, pid: 39120, name: "node", command: "node codegraph.js serve --mcp --path ~/Developer/shop",
                       directory: "\(home)/Developer/shop", minutes: 26 * 60, cpu: 0.1, starter: .unknown)
        mcp.helperRole = .mcpServer
        mcp.isLeftBehind = true
        return RunningSnapshot(servers: [preview, next, api, vite], browsers: [browser], jobs: [pipe, watch], others: [telemetry, mcp])
    }

    static let systemRoutines: [SystemRoutine] = [
        SystemRoutine(definition: AgentDefinition(label: "com.example.printer-helper", plistURL: URL(fileURLWithPath: "/Library/LaunchAgents/com.example.printer-helper.plist"),
                                                  program: "/bin/ls", arguments: ["/bin/ls"], triggers: Triggers(runAtLoad: true, keepAlive: true)),
                      kind: .agent, status: RuntimeStatus(isLoaded: true, state: "running", pid: 812, runs: 1)),
        SystemRoutine(definition: AgentDefinition(label: "com.example.vpn-daemon", plistURL: URL(fileURLWithPath: "/Library/LaunchDaemons/com.example.vpn-daemon.plist"),
                                                  program: "/bin/ls", arguments: ["/bin/ls", "--daemon"], triggers: Triggers(runAtLoad: true, keepAlive: true)),
                      kind: .daemon, status: nil),
        SystemRoutine(definition: AgentDefinition(label: "com.example.disk-cleanup", plistURL: URL(fileURLWithPath: "/Library/LaunchDaemons/com.example.disk-cleanup.plist"),
                                                  program: "/bin/ls", arguments: ["/bin/ls"], triggers: Triggers(calendar: [CalendarSlot(minute: 30, hour: 4)])),
                      kind: .daemon, status: nil),
    ]
}
#endif
