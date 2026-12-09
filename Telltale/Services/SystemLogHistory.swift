import Foundation

/// Reads past runs from the unified log. launchd writes one line when a job in the user's GUI
/// domain exits, readable without administrator rights:
///
///     subsystem: gui/501/com.jane.backup [45122]
///     message:   exited due to exit(0), ran for 3209ms
///
/// The log rotates within hours to a few days, so this only fills in recent runs.
nonisolated enum SystemLogHistory {
    static func predicate(uid: uid_t) -> String {
        #"process == "launchd" AND subsystem BEGINSWITH "gui/\#(uid)/" AND eventMessage BEGINSWITH "exited due to""#
    }

    @concurrent
    static func fetch(since: Date, labels: Set<String>, uid: uid_t = getuid()) async -> [String: [RunRecord]] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let arguments = ["show", "--style", "ndjson", "--start", formatter.string(from: since), "--predicate", predicate(uid: uid)]
        guard let result = try? await Shell.run("/usr/bin/log", arguments, timeout: .seconds(45)), result.succeeded else { return [:] }
        return parse(ndjson: result.stdout, uid: uid, labels: labels)
    }

    /// Groups exit lines by label, keeping only the labels asked for.
    static func parse(ndjson: String, uid: uid_t, labels: Set<String>, observedAt: Date = .now) -> [String: [RunRecord]] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        var result: [String: [RunRecord]] = [:]
        for line in ndjson.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let subsystem = entry["subsystem"] as? String,
                  let message = entry["eventMessage"] as? String,
                  let stamp = entry["timestamp"] as? String,
                  let end = formatter.date(from: stamp),
                  let label = label(fromSubsystem: subsystem, uid: uid), labels.contains(label),
                  let exit = parseMessage(message)
            else { continue }
            let start = exit.duration.map { end.addingTimeInterval(-$0) }
            result[label, default: []].append(RunRecord(start: start, end: end, exitCode: exit.code, signal: exit.signal, observedAt: observedAt, source: .systemLog))
        }
        return result
    }

    /// "gui/501/com.jane.backup [45122]" gives "com.jane.backup".
    static func label(fromSubsystem subsystem: String, uid: uid_t) -> String? {
        let prefix = "gui/\(uid)/"
        guard subsystem.hasPrefix(prefix) else { return nil }
        var rest = subsystem.dropFirst(prefix.count)
        if let bracket = rest.range(of: " [") { rest = rest[..<bracket.lowerBound] }
        return rest.isEmpty ? nil : String(rest)
    }

    /// "exited due to exit(1), ran for 289ms" or "exited due to SIGTERM | sent by launchd[1], ran for 13260374ms".
    static func parseMessage(_ message: String) -> (code: Int?, signal: String?, duration: TimeInterval?)? {
        guard message.hasPrefix("exited due to ") else { return nil }
        let duration = message.firstMatch(of: /ran for (\d+)ms/).flatMap { Double($0.1) }.map { $0 / 1000 }
        if let code = message.firstMatch(of: /exited due to exit\((-?\d+)\)/).flatMap({ Int($0.1) }) {
            return (code, nil, duration)
        }
        if let signal = message.firstMatch(of: /exited due to (SIG[A-Z0-9]+)/) {
            return (nil, String(signal.1), duration)
        }
        return nil
    }
}
