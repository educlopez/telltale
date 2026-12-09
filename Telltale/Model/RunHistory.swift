import Foundation

/// One finished run of a routine. launchd keeps no history, so Telltale writes these itself.
nonisolated struct RunRecord: Codable, Equatable, Identifiable, Sendable {
    enum Source: String, Codable, Sendable {
        /// Telltale saw the change while polling `launchctl print`.
        case observed
        /// Read from launchd's "exited due to" message in the unified log.
        case systemLog
    }

    var id = UUID()
    /// When the run started, if Telltale saw it start or the log said how long it ran.
    var start: Date?
    /// When the run ended, if known to within a poll.
    var end: Date?
    var exitCode: Int?
    /// "SIGTERM" or launchd's own wording, for runs killed by a signal.
    var signal: String?
    /// When Telltale noticed the run.
    var observedAt: Date
    var source: Source

    /// The best single time for the run, for sorting and for the day it belongs to.
    var date: Date { end ?? start ?? observedAt }

    var duration: TimeInterval? {
        guard let start, let end, end >= start else { return nil }
        return end.timeIntervalSince(start)
    }

    var succeeded: Bool { signal == nil && exitCode == 0 }

    /// Nil when nothing says how the run ended.
    var isKnown: Bool { exitCode != nil || signal != nil }

    /// Compares results across sources: launchctl says "Terminated: 15", the log says "SIGTERM".
    fileprivate var resultKey: Int? { exitCode ?? (signal != nil ? -1 : nil) }
}

/// Turns what polling sees into run records, and keeps each routine's list in order and capped.
nonisolated enum RunHistory {
    static let cap = 200

    /// A record when launchd's state shows a run finished since the last poll: the run count grew,
    /// the last exit status changed, or a running job stopped. Nil while a job is still running.
    static func transition(from previous: RuntimeStatus, to current: RuntimeStatus, startedAt: Date?, now: Date = .now) -> RunRecord? {
        guard !current.isRunning else { return nil }
        if previous.isRunning {
            return RunRecord(start: startedAt, end: now, exitCode: current.lastExitCode, signal: current.lastSignal, observedAt: now, source: .observed)
        }
        let ranAgain = (current.runs ?? 0) > (previous.runs ?? 0)
        let exitChanged = current.lastExitCode != nil && current.lastExitCode != previous.lastExitCode
        let signalChanged = current.lastSignal != nil && current.lastSignal != previous.lastSignal
        guard ranAgain || exitChanged || signalChanged else { return nil }
        // Started and finished between two polls: the end is somewhere in the last interval.
        return RunRecord(exitCode: current.lastExitCode, signal: current.lastSignal, observedAt: now, source: .observed)
    }

    /// Adds new records, drops ones that describe a run already listed, sorts oldest first,
    /// and keeps the newest `cap`.
    static func merge(_ existing: [RunRecord], _ incoming: [RunRecord], cap: Int = cap) -> [RunRecord] {
        var result = existing
        for record in incoming {
            if let index = result.firstIndex(where: { isSameRun($0, record) }) {
                // The log knows exact times; it replaces what polling guessed.
                if record.source == .systemLog && result[index].source == .observed {
                    result[index] = RunRecord(id: result[index].id, start: record.start, end: record.end, exitCode: record.exitCode ?? result[index].exitCode,
                                              signal: record.signal ?? result[index].signal, observedAt: result[index].observedAt, source: .systemLog)
                }
                continue
            }
            result.append(record)
        }
        result.sort { $0.date < $1.date }
        return Array(result.suffix(cap))
    }

    /// The same run seen twice: by the same source at the same moment, or by both sources
    /// within one poll interval with the same result.
    static func isSameRun(_ a: RunRecord, _ b: RunRecord, tolerance: TimeInterval = 45) -> Bool {
        let gap = abs(a.date.timeIntervalSince(b.date))
        if a.source == b.source { return gap < 1 && a.resultKey == b.resultKey }
        return gap <= tolerance && (a.resultKey == b.resultKey || a.resultKey == nil || b.resultKey == nil)
    }

    /// One summary per day for the last `count` days, oldest first, ending on `now`'s day.
    static func days(_ records: [RunRecord], count: Int = 14, now: Date = .now, calendar: Calendar = .current) -> [DaySummary] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let runs = records.filter { calendar.isDate($0.date, inSameDayAs: day) }
            return DaySummary(day: day, runs: runs.count, failures: runs.filter { $0.isKnown && !$0.succeeded }.count)
        }
    }
}

nonisolated struct DaySummary: Equatable, Sendable, Identifiable {
    var id: Date { day }
    let day: Date
    let runs: Int
    let failures: Int

    enum Result: Sendable { case none, success, failure }

    var result: Result { runs == 0 ? .none : failures > 0 ? .failure : .success }
}
