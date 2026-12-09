import Foundation
import Testing
@testable import Telltale

@Suite("New routine plists")
struct RoutineDraftTests {
    let logs = URL(fileURLWithPath: "/Users/jane/Library/Logs/Telltale")

    private func draft(_ action: RoutineDraft.Action, label: String = "com.jane.back-up-photos", triggers: Triggers = Triggers(calendar: [CalendarSlot(minute: 0, hour: 9)])) -> RoutineDraft {
        RoutineDraft(name: "Back Up Photos", label: label, action: action, triggers: triggers)
    }

    @Test func commandRunsThroughLoginZsh() {
        let plist = draft(.command("  ~/bin/backup.sh --quiet \n")).plist(logDirectory: logs)
        #expect(plist["ProgramArguments"] as? [String] == ["/bin/zsh", "-lc", "~/bin/backup.sh --quiet"])
        #expect(plist["Program"] == nil)
    }

    @Test func executableFileRunsDirectly() {
        let path = "/Users/jane/My Scripts/back up.sh"
        let plist = draft(.file(path)).plist(logDirectory: logs, isExecutable: { _ in true })
        // A path with spaces stays one argument; launchd never goes through a shell here.
        #expect(plist["ProgramArguments"] as? [String] == [path])
    }

    @Test func nonExecutableScriptRunsWithZsh() {
        let path = "/Users/jane/My Scripts/back up.sh"
        let plist = draft(.file(path)).plist(logDirectory: logs, isExecutable: { _ in false })
        #expect(plist["ProgramArguments"] as? [String] == ["/bin/zsh", "-l", path])
    }

    @Test func appsOpenAndWait() {
        let plist = draft(.file("/Applications/Photo Booth.app")).plist(logDirectory: logs, isExecutable: { _ in true })
        #expect(plist["ProgramArguments"] as? [String] == ["/usr/bin/open", "-W", "/Applications/Photo Booth.app"])
    }

    @Test func writesLabelLogsAndSchedule() {
        let plist = draft(.command("echo hi"), triggers: Triggers(calendar: [CalendarSlot(minute: 30, hour: 7, weekday: 1)], runAtLoad: true)).plist(logDirectory: logs)
        #expect(plist["Label"] as? String == "com.jane.back-up-photos")
        #expect(plist["StandardOutPath"] as? String == "/Users/jane/Library/Logs/Telltale/com.jane.back-up-photos.log")
        #expect(plist["StandardErrorPath"] as? String == "/Users/jane/Library/Logs/Telltale/com.jane.back-up-photos.err.log")
        #expect(plist["StartCalendarInterval"] as? [String: Int] == ["Hour": 7, "Minute": 30, "Weekday": 1])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["StartInterval"] == nil)
    }

    @Test func intervalSchedule() {
        let plist = draft(.command("echo hi"), triggers: Triggers(interval: 900)).plist(logDirectory: logs)
        #expect(plist["StartInterval"] as? Int == 900)
        #expect(plist["StartCalendarInterval"] == nil)
        #expect(plist["RunAtLoad"] as? Bool == false)
    }

    @Test func plistSerializesAndReadsBackAsTheSameRoutine() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let agents = dir.appending(path: "Agents folder")
        let logDir = dir.appending(path: "Logs with spaces/Telltale")
        let store = PlistStore(directory: agents, backupDirectory: dir.appending(path: "backups"))
        let new = draft(.command("/bin/echo hello"), triggers: Triggers(calendar: (1...5).map { CalendarSlot(minute: 0, hour: 8, weekday: $0) }))

        let url = try store.create(new, logDirectory: logDir)
        #expect(url == agents.appending(path: "com.jane.back-up-photos.plist"))
        #expect(FileManager.default.fileExists(atPath: logDir.path))

        let loaded = try #require(store.loadAll().first)
        #expect(loaded.label == new.label)
        #expect(loaded.triggers == new.triggers)
        #expect(loaded.stdoutPath == logDir.appending(path: "com.jane.back-up-photos.log").path)
        #expect(loaded.origin == .script)

        // Creating it twice never overwrites the first plist.
        #expect(throws: (any Error).self) { try store.create(new, logDirectory: logDir) }
    }

    @Test func deletesOnlyPlistsInItsOwnFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PlistStore(directory: dir.appending(path: "LaunchAgents"), backupDirectory: dir.appending(path: "backups"))
        let url = try store.create(draft(.command("echo")), logDirectory: dir.appending(path: "Logs"))
        let mine = try #require(store.loadAll().first)
        let foreign = AgentDefinition(label: "com.other", plistURL: URL(fileURLWithPath: "/Library/LaunchAgents/com.other.plist"), program: "/bin/ls", arguments: [], triggers: Triggers())

        var trashed: [URL] = []
        #expect(throws: (any Error).self) { try store.moveToTrash(foreign) { trashed.append($0) } }
        #expect(trashed.isEmpty)
        try store.moveToTrash(mine) { trashed.append($0); try FileManager.default.removeItem(at: $0) }
        #expect(trashed.map(\.lastPathComponent) == [url.lastPathComponent])
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func actionProblems() {
        #expect(draft(.command("   ")).actionProblem != nil)
        #expect(draft(.command("echo")).actionProblem == nil)
        #expect(draft(.file("")).actionProblem != nil)
        #expect(draft(.file("/no/such/file.sh")).actionProblem != nil)
        #expect(draft(.file("/tmp")).actionProblem == "Choose a script or an app, not a folder.")
        #expect(draft(.file("/bin/ls")).actionProblem == nil)
        #expect(draft(.file("/System/Applications/Calculator.app")).actionProblem == nil)
    }

    @Test func pathsWithSpacesAreNotBroken() {
        // A script whose folder has a space must not show up as a missing "/Users/x/My".
        let path = FileManager.default.temporaryDirectory.appending(path: "Telltale Test \(UUID().uuidString).sh").path
        FileManager.default.createFile(atPath: path, contents: Data("echo".utf8))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let agent = AgentDefinition(label: "com.jane.x", plistURL: URL(fileURLWithPath: "/tmp/x.plist"), program: "/bin/zsh", arguments: ["/bin/zsh", "-l", path], triggers: Triggers())
        #expect(agent.target == path)
        #expect(agent.missingPaths.isEmpty)
    }
}

@Suite("Routine labels")
struct RoutineLabelTests {
    @Test func slugs() {
        #expect(RoutineLabel.slug("Back Up Photos!") == "back-up-photos")
        #expect(RoutineLabel.slug("  Descargar  facturas (mes) ") == "descargar-facturas-mes")
        #expect(RoutineLabel.slug("Café & Crème") == "cafe-creme")
        #expect(RoutineLabel.slug("!!!") == "")
    }

    @Test func suggestionUsesTheShortUserName() {
        #expect(RoutineLabel.suggested(for: "Back Up Photos", user: "jane") == "com.jane.back-up-photos")
        #expect(RoutineLabel.suggested(for: "Sync", user: "Jane.Doe") == "com.janedoe.sync")
    }

    @Test func validation() {
        let taken: Set<String> = ["com.jane.sync"]
        #expect(RoutineLabel.problem(with: "com.jane.backup", taken: taken) == nil)
        #expect(RoutineLabel.problem(with: "com.jane.backup_v2-final", taken: taken) == nil)
        #expect(RoutineLabel.problem(with: "", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.jane.sync", taken: taken) == "A routine with this label already exists.")
        #expect(RoutineLabel.problem(with: "COM.JANE.SYNC", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.jane.", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: ".com.jane", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com..jane", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.jane/backup", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.jane.back up", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.jane.café", taken: taken) != nil)
        #expect(RoutineLabel.problem(with: "com.apple.backup", taken: taken) != nil)
        // An empty name gives "com.jane." which must not pass.
        #expect(RoutineLabel.problem(with: RoutineLabel.suggested(for: "", user: "jane"), taken: taken) != nil)
    }
}
