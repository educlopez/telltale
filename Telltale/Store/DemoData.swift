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

    static let items: [AgentItem] = [
        item("com.example.backup-photos", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 3)]), code: 0, runs: 14, minutesAgo: 420),
        item("com.example.download-invoices", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 8), CalendarSlot(minute: 0, hour: 20)], runAtLoad: true), code: 0, runs: 27, minutesAgo: 95),
        item("com.example.tidy-downloads", triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 10, weekday: 0)]), code: 1, runs: 3, minutesAgo: 2880),
        item("com.example.sync-notes", triggers: Triggers(interval: 900), code: 0, runs: 112, minutesAgo: 4, running: true),
        item("com.example.calendar-snapshot", triggers: Triggers(calendar: (1...5).map { CalendarSlot(minute: 0, hour: 8, weekday: $0) }), code: 0, runs: 6, minutesAgo: 300),
        item("com.example.weekly-report", triggers: Triggers(calendar: [CalendarSlot(minute: 30, hour: 18, weekday: 5)]), code: nil, runs: 0, minutesAgo: nil, off: true),
        item("com.example.mail-helper", program: "/System/Applications/Mail.app/Contents/MacOS/Mail", triggers: Triggers(runAtLoad: true, keepAlive: true), code: nil, runs: 1, minutesAgo: 600, running: true),
    ]
}
#endif
