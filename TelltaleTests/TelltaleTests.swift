import Foundation
import Testing
@testable import Telltale

@Suite("launchctl print")
struct RuntimeStatusTests {
    @Test func parsesTopLevelKeysOnly() {
        let output = """
        gui/501/com.example.download-invoices = {
        \tactive count = 0
        \tstate = not running
        \truns = 27
        \tlast exit code = 0
        \tevent triggers = {
        \t\tcom.example.x => {
        \t\t\tstate = active
        \t\t}
        \t}
        }
        """
        let status = RuntimeStatus.parse(output)
        #expect(status.isLoaded)
        #expect(status.state == "not running")
        #expect(status.runs == 27)
        #expect(status.lastExitCode == 0)
        #expect(!status.isRunning)
    }

    @Test func parsesNamedExitCode() {
        let status = RuntimeStatus.parse("x = {\n\tlast exit code = 78: EX_CONFIG\n\tpid = 123\n}")
        #expect(status.lastExitCode == 78)
        #expect(status.pid == 123)
        #expect(status.isRunning)
    }
}

@Suite("Triggers")
struct TriggerTests {
    @Test func readsSingleAndArrayCalendarIntervals() {
        let single = Triggers(plist: ["StartCalendarInterval": ["Hour": 8, "Minute": 0]])
        #expect(single.calendar == [CalendarSlot(minute: 0, hour: 8)])
        let many = Triggers(plist: ["StartCalendarInterval": [["Hour": 8, "Minute": 0], ["Hour": 20, "Minute": 0]], "RunAtLoad": true])
        #expect(many.calendar.count == 2)
        #expect(many.runAtLoad)
    }

    @Test func treatsWeekdaySevenAsSunday() {
        #expect(CalendarSlot(weekday: 7).weekday == 0)
    }

    @Test func nextRunIsTheNextMatchingTime() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        // Monday 2026-12-07 09:00
        let start = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9)))
        let triggers = Triggers(calendar: [CalendarSlot(minute: 0, hour: 10, weekday: 0)])
        let next = try #require(triggers.nextRuns(after: start, count: 1, calendar: cal).first)
        let parts = cal.dateComponents([.weekday, .hour, .day], from: next)
        #expect(parts.weekday == 1) // Sunday
        #expect(parts.day == 13)
        #expect(parts.hour == 10)
    }
}

@Suite("Occurrences")
struct OccurrenceTests {
    @Test func listsEveryRunInsideTheDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let start = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 9)))
        let day = DateInterval(start: start, duration: 86400)
        let twice = Triggers(calendar: [CalendarSlot(minute: 0, hour: 8), CalendarSlot(minute: 0, hour: 20)])
        #expect(twice.occurrences(in: day, calendar: cal).count == 2)
        #expect(Triggers(interval: 900).occurrences(in: day, calendar: cal).count == 97)
        // Wednesday 9 December has no Sunday run.
        #expect(Triggers(calendar: [CalendarSlot(minute: 0, hour: 10, weekday: 0)]).occurrences(in: day, calendar: cal).isEmpty)
    }
}

@Suite("Routine glyphs")
struct GlyphTests {
    @Test func picksTheJobFromTheLabel() {
        #expect(RoutineGlyph.match(label: "com.jane.download-invoices", target: "/bin/run.sh")?.symbol == "doc.text.fill")
        #expect(RoutineGlyph.match(label: "com.jane.backup-photos", target: "/bin/run.sh")?.hue == .blue)
        #expect(RoutineGlyph.match(label: "com.jane.tidy-downloads", target: "/bin/run.sh")?.symbol == "tray.full.fill")
    }

    @Test func readsTheScriptNameToo() {
        #expect(RoutineGlyph.match(label: "com.jane.job1", target: "/Users/jane/bin/sync_notes.sh")?.symbol == "arrow.triangle.2.circlepath")
    }

    @Test func ignoresTheReverseDNSPrefix() {
        // "ai" in the author part of the label must not make it an AI routine.
        #expect(RoutineGlyph.match(label: "ai.sapira.unknown-thing", target: "/bin/x") == nil)
    }
}

@Suite("Schedule descriptions")
struct DescriptionTests {
    @Test func weekdaysCollapseIntoARange() {
        let slots = (1...5).map { CalendarSlot(minute: 0, hour: 8, weekday: $0) }
        #expect(ScheduleDescription.describe(Triggers(calendar: slots, runAtLoad: false)).hasPrefix("Weekdays at "))
    }

    @Test func dailyTimesJoin() {
        let slots = [CalendarSlot(minute: 0, hour: 8), CalendarSlot(minute: 0, hour: 20)]
        let text = ScheduleDescription.describe(Triggers(calendar: slots))
        #expect(text.hasPrefix("Every day at "))
        #expect(text.contains(" and "))
    }

    @Test func intervals() {
        #expect(ScheduleDescription.describe(interval: 900) == "Every 15 minutes")
        #expect(ScheduleDescription.describe(interval: 3600) == "Every hour")
        #expect(ScheduleDescription.describe(interval: 7200) == "Every 2 hours")
    }

    @Test func loginOnly() {
        #expect(ScheduleDescription.describe(Triggers(runAtLoad: true)) == "At login only")
    }
}

@Suite("Editor rules")
struct RuleTests {
    @Test func roundTripsWeekdayRule() throws {
        let slots = (1...5).map { CalendarSlot(minute: 0, hour: 8, weekday: $0) }
        let rules = try #require(ScheduleRules.rules(from: slots))
        #expect(rules.count == 1)
        #expect(rules[0].days == [1, 2, 3, 4, 5])
        #expect(ScheduleRules.slots(from: rules) == slots)
    }

    @Test func refusesDayOfMonthSchedules() {
        #expect(ScheduleRules.rules(from: [CalendarSlot(minute: 0, hour: 8, day: 1)]) == nil)
    }
}

@Suite("Agent definition")
struct AgentTests {
    @Test func findsScriptBehindShell() {
        let agent = AgentDefinition(label: "com.example.x", plistURL: URL(fileURLWithPath: "/tmp/x.plist"),
                                    program: "/bin/bash", arguments: ["/bin/bash", "-l", "-c", "/Users/x/run.sh"], triggers: Triggers())
        #expect(agent.target == "/Users/x/run.sh")
        #expect(agent.origin == .script)
        #expect(agent.displayName == "X")
    }

    @Test func classifiesAppAgents() {
        let agent = AgentDefinition(label: "com.example.pipeline", plistURL: URL(fileURLWithPath: "/tmp/x.plist"),
                                    program: "/Applications/Acme.app/Contents/MacOS/host", arguments: [], triggers: Triggers())
        #expect(agent.origin == .app)
        #expect(agent.displayName == "Acme · Pipeline")
    }

    @Test func dropsTheAppPrefixFromTheLabel() {
        let agent = AgentDefinition(label: "com.setapp.DesktopClient.SetappAgent", plistURL: URL(fileURLWithPath: "/tmp/x.plist"),
                                    program: "/Applications/Setapp.app/Contents/Library/LaunchAgents/Setapp Agent.app/Contents/MacOS/Agent", arguments: [], triggers: Triggers())
        #expect(agent.displayName == "Setapp · Agent")
    }
}

@Suite("Plist editing")
struct PlistStoreTests {
    @Test func savesTriggersAndKeepsOtherKeys() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "com.test.plist")
        let original: [String: Any] = ["Label": "com.test", "ProgramArguments": ["/bin/zsh", "/x.sh"], "StartInterval": 60, "EnvironmentVariables": ["A": "1"]]
        try PropertyListSerialization.data(fromPropertyList: original, format: .xml, options: 0).write(to: url)

        let store = PlistStore(directory: dir, backupDirectory: dir.appending(path: "backups"))
        let agent = try #require(store.loadAll().first)
        try store.save(Triggers(calendar: [CalendarSlot(minute: 0, hour: 10, weekday: 0)], runAtLoad: false), for: agent)

        let saved = try PlistStore.readDictionary(at: url)
        #expect(saved["StartInterval"] == nil)
        #expect((saved["StartCalendarInterval"] as? [String: Int]) == ["Hour": 10, "Minute": 0, "Weekday": 0])
        #expect((saved["EnvironmentVariables"] as? [String: String]) == ["A": "1"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: "backups").path).count == 1)
    }
}
