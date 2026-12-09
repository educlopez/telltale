import Foundation

/// Sidebar selections that are sections, not routines. Usable off the main actor, so models can
/// point an activity event at the section that shows it.
nonisolated enum SectionID {
    static let today = "telltale.today"
    static let loginItems = "telltale.login-items"
    static let runningNow = "telltale.running-now"
    static let activity = "telltale.activity"
    static let worktrees = "telltale.worktrees"
    static let shell = "telltale.shell"
    static let agentPrefix = "telltale.agent."

    static func agentTool(_ id: String) -> String { agentPrefix + id }

    static func isSection(_ selection: String) -> Bool {
        selection.hasPrefix("telltale.")
    }
}
