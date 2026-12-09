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

    /// Folders a build or a package manager makes again, so losing them with a worktree loses nothing.
    static let rebuildable: Set<String> = ["node_modules", ".next", ".nuxt", ".svelte-kit", ".turbo", ".cache", ".parcel-cache", ".vite",
                                           "dist", "build", "out", ".build", "DerivedData", "target", "coverage", ".venv", "venv",
                                           "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".gradle", "Pods", ".expo", ".DS_Store",
                                           ".vercel", ".astro", ".output", "tmp", ".tmp", "vendor"]

    /// `git status --porcelain --untracked-files=all --ignored=matching`: changes and untracked files,
    /// and ignored paths outside rebuildable folders, all of which `git worktree remove` would delete.
    static func status(_ text: String) -> WorktreeStatus {
        var status = WorktreeStatus()
        for line in text.split(separator: "\n") where line.count > 3 {
            let code = line.prefix(2)
            let path = String(line.dropFirst(3))
            if code == "!!" {
                let parts = path.split(separator: "/").map(String.init)
                if !parts.contains(where: { rebuildable.contains($0) }) && !path.hasSuffix(".log") { status.ignoredAtRisk += 1 }
            } else {
                status.changes += 1
            }
        }
        return status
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

nonisolated struct WorktreeStatus: Equatable, Sendable {
    /// Modified, staged, deleted and untracked paths.
    var changes = 0
    /// Ignored files outside rebuildable folders, such as a `.env`.
    var ignoredAtRisk = 0
    var isClean: Bool { changes == 0 && ignoredAtRisk == 0 }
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
    /// Ignored files that are not in a rebuildable folder: removing the worktree would delete them.
    var ignoredAtRisk = 0
    var isDetached = false
    /// For a detached HEAD: whether a branch, tag or remote branch holds the commit.
    var headIsReachable = true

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
    /// A detached worktree on a commit nothing else holds is never offered: removing it loses the commit.
    var canRemove: Bool { isClean == true && !isLocked && !isMissing && (!isDetached || headIsReachable) }
}

nonisolated enum WorktreeFormat {
    static func size(_ kilobytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: kilobytes * 1024, countStyle: .file)
    }

    static func path(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
}
