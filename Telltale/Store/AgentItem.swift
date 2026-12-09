import Foundation

nonisolated enum AgentHealth: Sendable, Equatable {
    case running
    case ok
    case failing(Int)
    case broken(String)
    case off
    case idle

    var title: String {
        switch self {
        case .running: "Running"
        case .ok: "OK"
        case .failing(let code): code < 0 ? "Killed" : "Failed (\(code))"
        case .broken: "Broken"
        case .off: "Off"
        case .idle: "Not Run Yet"
        }
    }

    var needsAttention: Bool {
        switch self {
        case .failing, .broken: true
        default: false
        }
    }
}

/// An agent's definition plus what launchd and the file system say about it right now.
nonisolated struct AgentItem: Identifiable, Equatable, Sendable {
    var id: String { definition.label }
    var definition: AgentDefinition
    var status: RuntimeStatus
    var isDisabled: Bool
    /// Newest modification date among its log files: the best "last run" signal launchd gives us.
    var lastActivity: Date?

    var health: AgentHealth {
        if isDisabled || definition.disabledInPlist { return .off }
        if let missing = definition.missingPaths.first { return .broken("\(missing) does not exist.") }
        if status.isRunning { return .running }
        if let code = status.lastExitCode {
            if code == 78 { return .broken(ExitCodeExplanation.explain(78)) }
            return code == 0 ? .ok : .failing(code)
        }
        if status.lastSignal != nil { return .failing(-1) }
        if !status.isLoaded { return .off }
        return .idle
    }

    var nextRun: Date? {
        guard health != .off else { return nil }
        return definition.triggers.nextRuns(count: 1).first
    }
}
