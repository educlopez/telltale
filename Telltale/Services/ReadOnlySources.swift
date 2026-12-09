import Foundation

/// Read-only sources besides the user's LaunchAgents: the crontab, login items and the system folders.
/// Nothing here changes anything on the Mac.
nonisolated enum CronReader {
    /// The user's crontab. No crontab ("crontab: no crontab for jane") is an empty list, not an error.
    @concurrent
    static func read() async -> [CronJob] {
        guard let result = try? await Shell.run("/usr/bin/crontab", ["-l"]), result.succeeded else { return [] }
        return CronParser.parse(result.stdout)
    }
}

nonisolated struct BackgroundItemsError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

nonisolated enum BackgroundItemReader {
    /// Reads Background Task Management's list with `sfltool dumpbtm`. macOS asks for an
    /// administrator password first (cached for a few minutes), so this only runs when the user
    /// asks, with time to type it. It only prints, never changes, the list.
    @concurrent
    static func read(uid: uid_t = getuid()) async throws -> [BackgroundItem] {
        let result = try await Shell.run("/usr/bin/sfltool", ["dumpbtm"], timeout: .seconds(120))
        guard result.succeeded else {
            let message = [result.stderr, result.stdout].first { !$0.isEmpty }?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw BackgroundItemsError(message: message ?? "macOS didn’t share the list. It needs your administrator password; try again and enter it when asked.")
        }
        let items = BackgroundItemParser.parse(result.stdout, uid: uid)
        guard !items.isEmpty || result.stdout.contains("Records for UID") else {
            throw BackgroundItemsError(message: "sfltool printed nothing Telltale could read.")
        }
        return items
    }
}

/// An agent or daemon from `/Library/LaunchAgents` or `/Library/LaunchDaemons`. Shown, never changed.
nonisolated struct SystemRoutine: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case agent, daemon
        var title: String { self == .agent ? "Agent" : "Daemon" }
    }

    var id: String { "system.\(kind.rawValue).\(definition.label)" }
    let definition: AgentDefinition
    let kind: Kind
    /// From `launchctl print gui/<uid>/<label>` for agents. Daemons show their plist only.
    let status: RuntimeStatus?

    static let agentsDirectory = URL(fileURLWithPath: "/Library/LaunchAgents")
    static let daemonsDirectory = URL(fileURLWithPath: "/Library/LaunchDaemons")

    /// Reads both folders. Agents get their status in the user's domain, which needs no privileges.
    @concurrent
    static func loadAll(launchctl: LaunchctlService) async -> [SystemRoutine] {
        let agents = PlistStore(directory: agentsDirectory).loadAll()
        let daemons = PlistStore(directory: daemonsDirectory).loadAll()
        var result: [SystemRoutine] = []
        for agent in agents {
            let status = await launchctl.status(of: agent.label)
            result.append(SystemRoutine(definition: agent, kind: .agent, status: status))
        }
        result += daemons.map { SystemRoutine(definition: $0, kind: .daemon, status: nil) }
        return result
    }
}
