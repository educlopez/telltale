import Foundation

nonisolated struct LaunchctlError: LocalizedError {
    let command: String
    let message: String
    var errorDescription: String? { "\(command): \(message)" }
}

/// Thin wrapper over `/bin/launchctl` for the user's GUI domain.
nonisolated struct LaunchctlService: Sendable {
    let domain: String

    init(uid: uid_t = getuid()) {
        domain = "gui/\(uid)"
    }

    private func launchctl(_ arguments: [String]) async throws -> ShellResult {
        try await Shell.run("/bin/launchctl", arguments)
    }

    private func check(_ result: ShellResult, _ command: String) throws {
        guard result.succeeded else {
            let message = [result.stderr, result.stdout].first { !$0.isEmpty }?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw LaunchctlError(command: command, message: message ?? "exit code \(result.status)")
        }
    }

    func status(of label: String) async -> RuntimeStatus {
        guard let result = try? await launchctl(["print", "\(domain)/\(label)"]), result.succeeded else {
            return .notLoaded
        }
        return RuntimeStatus.parse(result.stdout)
    }

    /// Labels the user turned off with `launchctl disable` (persists across reboots).
    func disabledLabels() async -> Set<String> {
        guard let result = try? await launchctl(["print-disabled", domain]) else { return [] }
        var labels = Set<String>()
        for line in result.stdout.split(separator: "\n") where line.contains("=> disabled") || line.contains("=> true") {
            let parts = line.split(separator: "\"")
            if parts.count >= 2 { labels.insert(String(parts[1])) }
        }
        return labels
    }

    /// Starts the job now. `-k` kills a running instance first.
    func runNow(_ label: String) async throws {
        try check(try await launchctl(["kickstart", "-k", "\(domain)/\(label)"]), "Run Now")
    }

    func stop(_ label: String) async throws {
        try check(try await launchctl(["kill", "SIGTERM", "\(domain)/\(label)"]), "Stop")
    }

    /// Turns the job on: clears the persistent disable flag and loads the plist.
    func enable(_ agent: AgentDefinition) async throws {
        try check(try await launchctl(["enable", "\(domain)/\(agent.label)"]), "Turn On")
        let loaded = await status(of: agent.label).isLoaded
        if !loaded {
            try check(try await launchctl(["bootstrap", domain, agent.plistURL.path]), "Load")
        }
    }

    /// Turns the job off and keeps it off after a reboot.
    func disable(_ agent: AgentDefinition) async throws {
        try check(try await launchctl(["disable", "\(domain)/\(agent.label)"]), "Turn Off")
        if await status(of: agent.label).isLoaded {
            try check(try await launchctl(["bootout", "\(domain)/\(agent.label)"]), "Unload")
        }
    }

    /// Loads a new plist, so launchd starts scheduling it right away.
    func bootstrap(_ plistURL: URL) async throws {
        try check(try await launchctl(["bootstrap", domain, plistURL.path]), "Load")
    }

    /// Unloads a job before its plist goes to the Trash. A job that is not loaded needs nothing.
    func remove(_ label: String) async throws {
        guard await status(of: label).isLoaded else { return }
        try check(try await launchctl(["bootout", "\(domain)/\(label)"]), "Unload")
    }

    /// Reads a job in another domain, such as `system` for daemons. Never changes anything.
    func status(of label: String, inDomain other: String) async -> RuntimeStatus? {
        guard let result = try? await launchctl(["print", "\(other)/\(label)"]), result.succeeded else { return nil }
        return RuntimeStatus.parse(result.stdout)
    }

    /// Reloads a plist after editing it so launchd picks up the new schedule.
    func reload(_ agent: AgentDefinition) async throws {
        if await status(of: agent.label).isLoaded {
            try check(try await launchctl(["bootout", "\(domain)/\(agent.label)"]), "Unload")
            // bootout returns before launchd has fully removed the job.
            for _ in 0..<20 where await status(of: agent.label).isLoaded {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        try check(try await launchctl(["bootstrap", domain, agent.plistURL.path]), "Load")
    }
}
