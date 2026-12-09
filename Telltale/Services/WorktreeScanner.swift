import Foundation

nonisolated struct WorktreeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Finds git worktrees under the user's code folders. Reads with git, which never takes a lock here
/// (`GIT_OPTIONAL_LOCKS=0`). The one write is `remove`, and only for a clean worktree.
nonisolated enum WorktreeScanner {
    static let git = "/usr/bin/git"
    static let environment = ["GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"]
    /// Folders never worth walking into.
    static let skipped: Set<String> = ["node_modules", "Library", "DerivedData", "Pods", "vendor", "build", "dist", "target", "out", "coverage", "venv"]

    /// Folders with a `.git` directory, at most `maxDepth` levels below each root. Hidden folders,
    /// dependency folders and linked worktrees (a `.git` file) are skipped.
    static func repositories(under roots: [String], maxDepth: Int = 4, limit: Int = 2_000) -> [String] {
        let fm = FileManager.default
        var found: [String] = []
        var queue: [(String, Int)] = roots.map { ($0, 0) }
        var visited = 0
        while !queue.isEmpty, visited < 20_000, found.count < limit {
            let (folder, depth) = queue.removeFirst()
            visited += 1
            var isDir: ObjCBool = false
            let dotGit = (folder as NSString).appendingPathComponent(".git")
            if fm.fileExists(atPath: dotGit, isDirectory: &isDir) {
                if isDir.boolValue { found.append(folder) } else { continue }
            }
            guard depth < maxDepth, let names = try? fm.contentsOfDirectory(atPath: folder) else { continue }
            for name in names.sorted() where !name.hasPrefix(".") && !skipped.contains(name) && !name.hasSuffix(".app") {
                let child = (folder as NSString).appendingPathComponent(name)
                // Not through symbolic links, so a link cannot send the walk around in circles.
                guard let values = try? URL(fileURLWithPath: child).resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink != true else { continue }
                queue.append((child, depth + 1))
            }
        }
        return found
    }

    static func runGit(_ arguments: [String], timeout: Duration = .seconds(20)) async -> ShellResult? {
        try? await Shell.run(git, arguments, timeout: timeout, environment: environment)
    }

    @concurrent
    static func scan(roots: [String]) async -> [Worktree] {
        let repositories = repositories(under: roots)
        var result: [Worktree] = []
        // A few repositories at a time, so a scan never floods the Mac with git processes.
        for chunk in stride(from: 0, to: repositories.count, by: 6).map({ Array(repositories[$0..<min($0 + 6, repositories.count)]) }) {
            await withTaskGroup(of: [Worktree].self) { group in
                for repository in chunk { group.addTask { await inspect(repository: repository) } }
                for await trees in group { result += trees }
            }
        }
        // One worktree can be listed by two scans of nested folders; keep one.
        var seen = Set<String>()
        return result.filter { seen.insert($0.path).inserted }.sorted { ($0.repositoryName, $0.path) < ($1.repositoryName, $1.path) }
    }

    /// The linked worktrees of one repository, with their state.
    static func inspect(repository: String) async -> [Worktree] {
        guard let list = await runGit(["-C", repository, "worktree", "list", "--porcelain"]), list.succeeded else { return [] }
        let records = WorktreeParser.parse(list.stdout)
        guard records.count > 1 else { return [] }
        let main = records[0].path
        let base = await baseBranch(repository)
        var merged = Set<String>()
        if let base, let output = await runGit(["-C", repository, "branch", "--merged", base, "--format=%(refname:short)"]) {
            merged = Set(output.stdout.split(separator: "\n").map(String.init))
        }
        let remotes = Set(await runGit(["-C", repository, "for-each-ref", "--format=%(refname:short)", "refs/remotes"])?.stdout.split(separator: "\n").map(String.init) ?? [])
        let upstreams = WorktreeParser.upstreams(await runGit(["-C", repository, "for-each-ref", "--format=%(refname:short)|%(upstream:short)|%(upstream:track)", "refs/heads"])?.stdout ?? "")

        var trees: [Worktree] = []
        for record in records.dropFirst() where !record.isBare {
            var tree = Worktree(path: record.path, repository: main, branch: record.branch, head: record.head)
            tree.isLocked = record.isLocked
            tree.isMissing = record.isPrunable || !FileManager.default.fileExists(atPath: record.path)
            if let branch = record.branch {
                tree.isMerged = merged.contains(branch) && branch != base.map { $0.replacingOccurrences(of: "origin/", with: "") }
                let upstream = upstreams[branch]
                tree.upstreamGone = upstream?.gone ?? false
                tree.existsOnRemote = (upstream.map { remotes.contains($0.upstream) } ?? false) || remotes.contains("origin/\(branch)")
            }
            if record.isDetached, let head = record.head {
                tree.isDetached = true
                tree.headIsReachable = await isReachable(head, in: repository)
            }
            if !tree.isMissing {
                if let status = await status(of: record.path) {
                    tree.changedFiles = status.changes
                    tree.ignoredAtRisk = status.ignoredAtRisk
                    tree.isClean = status.isClean
                }
                if let log = await runGit(["-C", record.path, "log", "-1", "--format=%ct"]), let seconds = TimeInterval(log.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    tree.lastCommit = Date(timeIntervalSince1970: seconds)
                }
            }
            trees.append(tree)
        }
        return trees
    }

    /// Everything `git worktree remove` would delete, whatever the repository's own settings say:
    /// untracked files are always listed one by one, and ignored files are listed too, so one that is
    /// not a rebuildable folder (a `.env`, say) counts as something to lose.
    static func status(of path: String) async -> WorktreeStatus? {
        guard let result = await runGit(["-C", path, "-c", "status.showUntrackedFiles=all",
                                         "status", "--porcelain", "--untracked-files=all", "--ignored=matching"]),
              result.succeeded else { return nil }
        return WorktreeParser.status(result.stdout)
    }

    /// Whether a commit is on any branch, tag or remote branch, so removing a detached worktree that sits
    /// on it loses nothing.
    static func isReachable(_ commit: String, in repository: String) async -> Bool {
        guard let result = await runGit(["-C", repository, "for-each-ref", "--contains", commit, "--count=1", "--format=%(refname)",
                                         "refs/heads", "refs/tags", "refs/remotes"]), result.succeeded else { return false }
        return !result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `origin/main` when the remote says so, otherwise a local main or master.
    static func baseBranch(_ repository: String) async -> String? {
        if let head = await runGit(["-C", repository, "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"]), head.succeeded {
            let name = head.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        for candidate in ["main", "master"] {
            if let check = await runGit(["-C", repository, "rev-parse", "--verify", "--quiet", "refs/heads/\(candidate)"]), check.succeeded { return candidate }
        }
        return nil
    }

    /// Kilobytes on disk, from `du -sk`. Can take a while for a worktree with node_modules.
    @concurrent
    static func size(of path: String) async -> Int64? {
        guard let result = try? await Shell.run("/usr/bin/du", ["-sk", path], timeout: .seconds(120), environment: ["LC_ALL": "C"]) else { return nil }
        // du still prints a total when it could not read some subfolders.
        let first = result.stdout.split(whereSeparator: \.isWhitespace).first
        return first.flatMap { Int64($0) }
    }

    /// `git worktree remove` then `git worktree prune`, never with --force. Checks again first that the
    /// path is a linked worktree of that repository (not its main one, not locked), that a detached HEAD
    /// is held by a branch or tag, and that nothing would be lost: no changes, no untracked files
    /// (whatever `status.showUntrackedFiles` says), no ignored files outside rebuildable folders.
    @concurrent
    static func remove(path: String, repository: String) async throws {
        guard let list = await runGit(["-C", repository, "worktree", "list", "--porcelain"]), list.succeeded else {
            throw WorktreeError(message: "Telltale couldn’t read the worktrees of \((repository as NSString).lastPathComponent).")
        }
        let records = WorktreeParser.parse(list.stdout)
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        func same(_ other: String) -> Bool { URL(fileURLWithPath: other).standardizedFileURL.resolvingSymlinksInPath().path == standardized }
        guard let first = records.first, !same(first.path), let record = records.dropFirst().first(where: { same($0.path) }) else {
            throw WorktreeError(message: "\((path as NSString).abbreviatingWithTildeInPath) isn’t a linked worktree of this repository.")
        }
        guard !record.isLocked else {
            throw WorktreeError(message: "The worktree is locked. Telltale doesn’t remove locked worktrees.")
        }
        // A detached worktree on a commit no branch or tag holds: removing it would lose that commit.
        if record.isDetached {
            guard let head = record.head, await isReachable(head, in: repository) else {
                throw WorktreeError(message: "The worktree is on a commit no branch or tag holds. Telltale doesn’t remove it, so the commit isn’t lost.")
            }
        }
        guard let status = await status(of: path) else {
            throw WorktreeError(message: "Telltale couldn’t check the worktree for changes.")
        }
        guard status.isClean else {
            throw WorktreeError(message: "The worktree has changes now. Telltale only removes worktrees with nothing to lose.")
        }
        guard let removal = try? await Shell.run(git, ["-C", repository, "worktree", "remove", path], timeout: .seconds(120), environment: ["GIT_TERMINAL_PROMPT": "0"]) else {
            throw WorktreeError(message: "git didn’t run.")
        }
        guard removal.succeeded else {
            throw WorktreeError(message: removal.stderr.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "git couldn’t remove the worktree.")
        }
        _ = await runGit(["-C", repository, "worktree", "prune"])
    }
}

nonisolated extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
