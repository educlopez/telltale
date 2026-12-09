import Foundation
import Testing
@testable import Telltale

@Suite("Run history")
struct RunHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func status(runs: Int?, code: Int? = nil, running: Bool = false, signal: String? = nil) -> RuntimeStatus {
        RuntimeStatus(isLoaded: true, state: running ? "running" : "not running", pid: running ? 99 : nil, runs: runs, lastExitCode: code, lastSignal: signal)
    }

    @Test func runningToStoppedRecordsStartEndAndCode() throws {
        let started = now.addingTimeInterval(-42)
        let record = try #require(RunHistory.transition(from: status(runs: 3, running: true), to: status(runs: 3, code: 0), startedAt: started, now: now))
        #expect(record.start == started)
        #expect(record.end == now)
        #expect(record.duration == 42)
        #expect(record.succeeded)
        #expect(record.source == .observed)
    }

    @Test func runCountIncreaseBetweenPolls() throws {
        let record = try #require(RunHistory.transition(from: status(runs: 3, code: 0), to: status(runs: 4, code: 0), startedAt: nil, now: now))
        #expect(record.start == nil)
        #expect(record.end == nil)
        #expect(record.observedAt == now)
        #expect(record.exitCode == 0)
    }

    @Test func exitCodeChangeWithoutRunCount() throws {
        let record = try #require(RunHistory.transition(from: status(runs: nil, code: 0), to: status(runs: nil, code: 78), startedAt: nil, now: now))
        #expect(record.exitCode == 78)
        #expect(!record.succeeded)
    }

    @Test func signalChange() throws {
        let record = try #require(RunHistory.transition(from: status(runs: 1, code: nil), to: status(runs: 1, signal: "Terminated: 15"), startedAt: nil, now: now))
        #expect(record.signal == "Terminated: 15")
        #expect(!record.succeeded)
    }

    @Test func nothingChangedRecordsNothing() {
        #expect(RunHistory.transition(from: status(runs: 3, code: 0), to: status(runs: 3, code: 0), startedAt: nil, now: now) == nil)
    }

    @Test func stillRunningRecordsNothing() {
        #expect(RunHistory.transition(from: status(runs: 3, code: 0), to: status(runs: 4, running: true), startedAt: nil, now: now) == nil)
        #expect(RunHistory.transition(from: status(runs: 4, running: true), to: status(runs: 4, running: true), startedAt: nil, now: now) == nil)
    }

    @Test func reloadResettingTheCountRecordsNothing() {
        #expect(RunHistory.transition(from: status(runs: 12, code: 0), to: status(runs: 0), startedAt: nil, now: now) == nil)
        #expect(RunHistory.transition(from: .notLoaded, to: status(runs: 0), startedAt: nil, now: now) == nil)
    }

    @Test func capKeepsTheNewest() {
        let records = (0..<250).map { RunRecord(end: now.addingTimeInterval(Double($0) * 60), exitCode: 0, observedAt: now, source: .observed) }
        let merged = RunHistory.merge([], records)
        #expect(merged.count == 200)
        #expect(merged.first?.end == now.addingTimeInterval(50 * 60))
        #expect(merged.last?.end == now.addingTimeInterval(249 * 60))
        #expect(RunHistory.merge(merged, [RunRecord(end: now.addingTimeInterval(300 * 60), exitCode: 1, observedAt: now, source: .observed)]).count == 200)
    }

    @Test func mergeSortsAndDropsDuplicates() {
        let a = RunRecord(end: now, exitCode: 0, observedAt: now, source: .observed)
        let b = RunRecord(end: now.addingTimeInterval(-3600), exitCode: 0, observedAt: now, source: .observed)
        let merged = RunHistory.merge([a], [b, a])
        #expect(merged.map(\.id) == [b.id, a.id])
    }

    @Test func logRecordReplacesTheObservedGuess() {
        let observed = RunRecord(exitCode: 0, observedAt: now, source: .observed)
        let logged = RunRecord(start: now.addingTimeInterval(-20), end: now.addingTimeInterval(-15), exitCode: 0, observedAt: now, source: .systemLog)
        let merged = RunHistory.merge([observed], [logged])
        #expect(merged.count == 1)
        #expect(merged[0].id == observed.id)
        #expect(merged[0].duration == 5)
        #expect(merged[0].source == .systemLog)
    }

    @Test func differentResultsAreDifferentRuns() {
        let observed = RunRecord(exitCode: 1, observedAt: now, source: .observed)
        let logged = RunRecord(end: now.addingTimeInterval(-10), exitCode: 0, observedAt: now, source: .systemLog)
        #expect(RunHistory.merge([observed], [logged]).count == 2)
    }

    @Test func fourteenDayStrip() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15)))
        let yesterday = today.addingTimeInterval(-86400)
        let records = [
            RunRecord(end: today, exitCode: 0, observedAt: today, source: .observed),
            RunRecord(end: yesterday, exitCode: 0, observedAt: yesterday, source: .observed),
            RunRecord(end: yesterday.addingTimeInterval(60), exitCode: 2, observedAt: yesterday, source: .observed),
            RunRecord(end: today.addingTimeInterval(-20 * 86400), exitCode: 0, observedAt: today, source: .observed),
        ]
        let days = RunHistory.days(records, now: today, calendar: calendar)
        #expect(days.count == 14)
        #expect(days.last?.result == .success)
        #expect(days[12].runs == 2)
        #expect(days[12].result == .failure)
        #expect(days.first?.result == DaySummary.Result.none)
    }

    @Test func storeWritesCapsAndReadsBack() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir, cap: 5)
        let records = (0..<8).map { RunRecord(end: now.addingTimeInterval(Double($0) * 60), exitCode: 0, observedAt: now, source: .observed) }
        try await store.add(["com.jane.sync": records])
        let loaded = await store.load("com.jane.sync")
        #expect(loaded.count == 5)
        #expect(loaded.last?.end == now.addingTimeInterval(7 * 60))
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "com.jane.sync.json").path))
    }
}

@Suite("Unified log history")
struct SystemLogHistoryTests {
    let sample = """
    {"subsystem":"gui\\/501\\/dev.example.triage [45122]","eventMessage":"exited due to exit(0), ran for 3209ms","timestamp":"2026-12-09 09:00:08.290102+0100","processID":1}
    {"subsystem":"gui\\/501\\/com.example.updater [22048]","eventMessage":"exited due to exit(1), ran for 289ms","timestamp":"2026-12-09 01:04:05.000000+0100"}
    {"subsystem":"gui\\/501\\/com.example.helper [40813]","eventMessage":"exited due to SIGTERM | sent by launchd[1], ran for 13260374ms","timestamp":"2026-12-09 08:59:51.500000+0100"}
    {"subsystem":"gui\\/502\\/dev.example.triage [1]","eventMessage":"exited due to exit(0), ran for 1ms","timestamp":"2026-12-09 09:00:08.290102+0100"}
    {"count":4,"finished":1}
    """

    @Test func parsesExitLinesForKnownLabels() throws {
        let result = SystemLogHistory.parse(ndjson: sample, uid: 501, labels: ["dev.example.triage", "com.example.updater", "com.example.helper"])
        let triage = try #require(result["dev.example.triage"]?.first)
        #expect(result["dev.example.triage"]?.count == 1)
        #expect(triage.exitCode == 0)
        #expect(triage.source == .systemLog)
        #expect(abs((triage.duration ?? 0) - 3.209) < 0.001)
        #expect(result["com.example.updater"]?.first?.exitCode == 1)
        #expect(result["com.example.helper"]?.first?.signal == "SIGTERM")
        #expect(result["com.example.helper"]?.first?.exitCode == nil)
    }

    @Test func ignoresOtherLabels() {
        #expect(SystemLogHistory.parse(ndjson: sample, uid: 501, labels: ["com.other"]).isEmpty)
    }

    @Test func subsystemLabels() {
        #expect(SystemLogHistory.label(fromSubsystem: "gui/501/com.jane.backup [45122]", uid: 501) == "com.jane.backup")
        #expect(SystemLogHistory.label(fromSubsystem: "gui/501/com.jane.backup", uid: 501) == "com.jane.backup")
        #expect(SystemLogHistory.label(fromSubsystem: "pid/76488/com.apple.x [1]", uid: 501) == nil)
    }

    @Test func messages() {
        #expect(SystemLogHistory.parseMessage("exited due to exit(78), ran for 12ms")?.code == 78)
        #expect(SystemLogHistory.parseMessage("exited due to SIGKILL | sent by mds[373], ran for 95605ms")?.signal == "SIGKILL")
        #expect(SystemLogHistory.parseMessage("service state: exited") == nil)
    }
}
