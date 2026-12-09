import Foundation

/// One block of `git worktree list --porcelain`.
nonisolated struct WorktreeRecord: Equatable, Sendable {
    var path: String
    var head: String?
    /// "feature/x", without refs/heads/.
    var branch: String?
    var isDetached = false
    var isBare = false
    var isLocked = false
    var isPrunable = false
}

nonisolated enum WorktreeParser {
    /// Parses `git worktree list --porcelain`. The first record is the main worktree.
    static func parse(_ text: String) -> [WorktreeRecord] {
        var records: [WorktreeRecord] = []
        var current: WorktreeRecord?
        for line in text.components(separatedBy: "\n") {
            if line.isEmpty {
                if let current { records.append(current) }
                current = nil
                continue
            }
            let (key, value) = split(line)
            if key == "worktree" {
                if let current { records.append(current) }
                current = WorktreeRecord(path: value)
                continue
            }
            switch key {
            case "HEAD": current?.head = value
            case "branch": current?.branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst(11)) : value
            case "detached": current?.isDetached = true
            case "bare": current?.isBare = true
            case "locked": current?.isLocked = true
            case "prunable": current?.isPrunable = true
            default: break
            }
        }
        if let current { records.append(current) }
        return records
    }

    private static func split(_ line: String) -> (String, String) {
        guard let space = line.firstIndex(of: " ") else { return (line, "") }
        return (String(line[..<space]), String(line[line.index(after: space)...]))
    }

    /// `git for-each-ref --format='%(refname:short)|%(upstream:short)|%(upstream:track)' refs/heads`:
    /// each local branch's upstream, and whether that upstream is gone.
    static func upstreams(_ text: String) -> [String: (upstream: String, gone: Bool)] {
        var result: [String: (String, Bool)] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, !parts[1].isEmpty else { continue }
            result[parts[0]] = (parts[1], parts[2].contains("gone"))
        }
        return result
    }
}

/// A linked worktree (never the main one), with what Telltale found out about it.
nonisolated struct Worktree: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    /// The main worktree of its repository.
    let repository: String
    let branch: String?
    let head: String?
    var lastCommit: Date?
    /// Nil when `git status` failed, for example because the folder is gone.
    var isClean: Bool?
    var changedFiles = 0
    var isMerged = false
    var existsOnRemote = false
    var upstreamGone = false
    var isLocked = false
    var isMissing = false

    var repositoryName: String { (repository as NSString).lastPathComponent }
    var name: String { (path as NSString).lastPathComponent }

    /// Created by a coding agent's isolation, such as Claude Code's `.claude/worktrees/agent-…`.
    var isAgentWorktree: Bool { path.contains("/.claude/worktrees/") || path.contains("/.codex/worktrees/") }

    static let staleAge: TimeInterval = 14 * 86400

    /// Clean and merged or deleted upstream, older than 14 days, or made by an agent.
    func isLeftOver(now: Date = .now) -> Bool {
        if isMissing { return true }
        if isClean == true && (isMerged || upstreamGone) { return true }
        if let lastCommit, now.timeIntervalSince(lastCommit) > Self.staleAge { return true }
        return path.contains("/.claude/worktrees/agent-")
    }

    /// Why it is flagged, in a few words.
    func leftOverReasons(now: Date = .now) -> [String] {
        var reasons: [String] = []
        if isMissing { reasons.append("folder is gone") }
        if isClean == true && isMerged { reasons.append("branch merged") }
        if isClean == true && upstreamGone { reasons.append("branch deleted upstream") }
        if let lastCommit, now.timeIntervalSince(lastCommit) > Self.staleAge { reasons.append("no commits for \(Int(now.timeIntervalSince(lastCommit) / 86400)) days") }
        if path.contains("/.claude/worktrees/agent-") { reasons.append("made by an agent") }
        return reasons
    }

    /// Remove Worktree is offered only when nothing would be lost.
    var canRemove: Bool { isClean == true && !isLocked && !isMissing }
}

nonisolated enum WorktreeFormat {
    static func size(_ kilobytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: kilobytes * 1024, countStyle: .file)
    }

    static func path(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}
