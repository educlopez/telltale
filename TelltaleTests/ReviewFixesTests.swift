import Foundation
import Testing
@testable import Telltale

/// Regression tests for the 1.4 review: secrets, identities, the activity log, and worktree safety.
/// Values in fixtures are plain fake words, not secret-shaped strings.
@Suite("Review fixes: redaction and identity")
struct RedactionReviewTests {
    @Test func secretNameChecksEveryOccurrence() {
        #expect(Redaction.isSecretName("SSH_KEYRING_KEY"))
        #expect(Redaction.isSecretName("PASSPORT_PASS"))
        #expect(!Redaction.isSecretName("KEYRING_PATH"))
        #expect(!Redaction.isSecretName("KEYBOARD_KEYMAP"))
    }

    @Test func quotedAssignmentsWithEscapedQuotes() {
        #expect(Redaction.redactCommand(#"export API_KEY="alpha \" beta""#) == "export API_KEY=••••")
        #expect(Redaction.redactCommand(#"export DB_PASSWORD="one \"two\" three" && run"#) == "export DB_PASSWORD=•••• && run")
        #expect(Redaction.redactCommand("export EDITOR=\"code -w\"") == "export EDITOR=\"code -w\"")
    }

    @Test func anyWhitespaceBeforeAFlagValue() {
        #expect(Redaction.redactCommand("db --password    \(String(repeating: "q", count: 7)) --verbose") == "db --password    •••• --verbose")
        #expect(Redaction.redactCommand("db --token\thunter2") == "db --token\t••••")
    }

    @Test func userinfoInAnyScheme() {
        #expect(Redaction.redactURL("postgresql://app:hunter2@db.local:5432/shop") == "postgresql://app:••••@db.local:5432/shop")
        #expect(Redaction.redactURL("redis://:hunter2@cache:6379") == "redis://:••••@cache:6379")
        #expect(Redaction.redactURL("mongodb+srv://jane:hunter2@cluster0.example.net/x") == "mongodb+srv://jane:••••@cluster0.example.net/x")
        #expect(Redaction.redactURL("https://example.com/path") == "https://example.com/path")
    }

    @Test func mcpArgumentsAreRedactedOneByOne() {
        func summary(_ args: [String]) -> String {
            FootprintParser.mcpServer(name: "db", config: ["command": "db-mcp", "args": args], tool: "t", path: "/p", scope: nil, modified: nil).summary
        }
        let joined = summary(["--password=correct horse", "--port", "5432"])
        #expect(joined == "db-mcp --password=•••• --port 5432")
        #expect(!joined.contains("horse") && !joined.contains("correct"))
        let pair = summary(["--password", "correct horse", "serve"])
        #expect(pair == "db-mcp --password •••• serve")
        #expect(summary(["DB_TOKEN=plainword", "serve"]) == "db-mcp DB_TOKEN=•••• serve")
        #expect(summary(["-y", "@scope/server", "/Users/jane/My Files"]) == "db-mcp -y @scope/server \"/Users/jane/My Files\"")
    }

    @Test func secretFilesMaskWholeQuotedValues() {
        let text = #"""
        export SERVICE_NOTE="two words \" and more"
        export OTHER='single quoted value'
        """#
        let file = ShellStartup.file(path: "/Users/jane/.zsh/secrets.zsh", text: text, modified: nil)
        #expect(file.lines.map(\.text) == ["export SERVICE_NOTE=••••", "export OTHER=••••"])
        for line in file.lines {
            #expect(!line.text.contains("words") && !line.text.contains("more") && !line.text.contains("quoted"))
        }
    }

    @Test func itemIdentityIncludesTheDefiningFile() {
        let root: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
        let shared = FootprintParser.hooks(root, tool: "claude-code", path: "/h/.claude/settings.json")
        let local = FootprintParser.hooks(root, tool: "claude-code", path: "/h/.claude/settings.local.json")
        #expect(shared[0].name == local[0].name)
        #expect(shared[0].id != local[0].id)

        let rootFile = FootprintItem(tool: "claude-code", kind: .instructions, name: "CLAUDE.md", summary: "", path: "/p/CLAUDE.md", scope: "/p")
        let nested = FootprintItem(tool: "claude-code", kind: .instructions, name: "CLAUDE.md", summary: "", path: "/p/.claude/CLAUDE.md", scope: "/p")
        #expect(rootFile.id != nested.id)
        #expect(ActivityPrint.agents([AgentTool(id: "claude-code", name: "Claude Code", home: "/h", items: shared + local + [rootFile, nested])]).count == 4)

        // A plugin keeps its identity when an update moves its install folder.
        let installed: [String: Any] = ["plugins": ["p@m": [["installPath": "/cache/p/1.0.0", "version": "1.0.0"]]]]
        let updated: [String: Any] = ["plugins": ["p@m": [["installPath": "/cache/p/1.1.0", "version": "1.1.0"]]]]
        let before = FootprintParser.claudePlugins(installed, enabled: [:], path: "/i.json")[0]
        let after = FootprintParser.claudePlugins(updated, enabled: [:], path: "/i.json")[0]
        #expect(before.id == after.id)
        #expect(before.path != after.path)
    }

    @Test func cronIdentityIsAHashNotTheCommand() throws {
        let command = "curl -s https://example.com/hook?key=plainword >/dev/null"
        let jobs = CronParser.parse("*/5 * * * * \(command)\n")
        let prints = ActivityPrint.cron(jobs)
        let key = try #require(prints.keys.first)
        #expect(key.hasPrefix("cron:") && key.count == 5 + 64)
        #expect(key == ActivityPrint.cronKey(command))
        let encoded = String(decoding: try JSONEncoder().encode(prints), as: UTF8.self)
        #expect(!encoded.contains("example.com") && !encoded.contains("plainword"))
        #expect(prints[key]?.detail == "*/5 * * * *")
    }
}

@Suite("Review fixes: activity log")
struct ActivityStoreReviewTests {
    @Test func aFailedWriteKeepsTheBaselineAndReports() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "telltale-activity-fail-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let directory = root.appending(path: "Activity")
        // A file where the folder should be: every write fails.
        try Data("x".utf8).write(to: directory)
        let store = ActivityStore(directory: directory)
        let prints: @Sendable () -> [String: ActivityPrint] = { ["a": ActivityPrint(title: "a", category: .hook, hash: "1")] }
        await #expect(throws: (any Error).self) { try await store.record(.agents, prints) }
        #expect(await store.loadEvents().isEmpty)

        // Once the disk works again, the same change is found again, and both halves land in one file.
        try FileManager.default.removeItem(at: directory)
        let retry = try await store.record(.agents, prints)
        #expect(retry.new.map(\.change) == [.started])
        let saved = try Data(contentsOf: directory.appending(path: "activity.json"))
        let object = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        #expect(object["snapshot"] != nil && (object["events"] as? [Any])?.count == 1)
    }

    @Test @MainActor func theStoreSurfacesWriteErrors() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "telltale-activity-surface-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let directory = root.appending(path: "Activity")
        try Data("x".utf8).write(to: directory)
        let store = AgentStore(activity: ActivityStore(directory: directory), isDemo: false)
        await store.recordActivity(.agents) { [:] }
        #expect(store.activityError != nil)
        try FileManager.default.removeItem(at: directory)
        await store.recordActivity(.agents) { [:] }
        #expect(store.activityError == nil)
    }
}

@Suite("Review fixes: worktree status")
struct WorktreeStatusReviewTests {
    @Test func statusCountsUntrackedAndPreciousIgnoredFiles() {
        #expect(WorktreeParser.status("").isClean)
        #expect(WorktreeParser.status("!! node_modules/\n!! .next/\n!! packages/web/dist/\n!! debug.log\n").isClean)
        let untracked = WorktreeParser.status("?? notes.txt\n")
        #expect(untracked.changes == 1 && !untracked.isClean)
        let env = WorktreeParser.status("!! node_modules/\n!! .env\n")
        #expect(env.changes == 0 && env.ignoredAtRisk == 1 && !env.isClean)
        #expect(WorktreeParser.status(" M README.md\nA  new.swift\n").changes == 2)
    }

    @Test func detachedOnAnUnheldCommitIsNotRemovable() {
        var tree = Worktree(path: "/r/wt", repository: "/r", branch: nil, head: "abc1234def")
        tree.isClean = true
        tree.isDetached = true
        tree.headIsReachable = false
        #expect(!tree.canRemove)
        tree.headIsReachable = true
        #expect(tree.canRemove)
        let text = WorktreesView.confirmation(for: tree, size: nil)
        #expect(text.contains("detached at abc1234"))
        #expect(!text.contains("The branch and its commits stay"))
        var preciousIgnored = Worktree(path: "/r/wt2", repository: "/r", branch: "b", head: nil)
        preciousIgnored.isClean = false
        preciousIgnored.ignoredAtRisk = 1
        #expect(!preciousIgnored.canRemove)
    }
}

/// Real git on throwaway repositories under the temporary folder. Never touches a real repository.
@Suite("Review fixes: worktrees on temporary repositories", .serialized)
struct WorktreeTempRepoTests {
    /// A repository of its own, isolated from the user's git config for setup commands.
    struct TempRepo {
        let root: URL
        var repo: URL { root.appending(path: "repo") }

        init() throws {
            root = FileManager.default.temporaryDirectory.appending(path: "telltale-review-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root.appending(path: "repo"), withIntermediateDirectories: true)
        }

        @discardableResult
        func git(_ arguments: [String], in folder: URL? = nil) async throws -> ShellResult {
            let result = try await Shell.run("/usr/bin/git", ["-C", (folder ?? repo).path, "-c", "user.name=Telltale Test", "-c", "user.email=test@example.com",
                                                              "-c", "commit.gpgsign=false"] + arguments,
                                             environment: ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0"])
            try #require(result.succeeded, "git \(arguments.joined(separator: " ")) failed: \(result.stderr)")
            return result
        }

        func initialCommit() async throws {
            try await git(["init", "-q", "-b", "main"])
            try "hello\n".write(to: repo.appending(path: "README.md"), atomically: true, encoding: .utf8)
            try await git(["add", "README.md"])
            try await git(["commit", "-q", "-m", "init"])
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    @Test func untrackedFilesCountEvenWhenTheRepoHidesThem() async throws {
        let temp = try TempRepo()
        defer { temp.remove() }
        try await temp.initialCommit()
        let path = temp.root.appending(path: "wt-hidden").path
        try await temp.git(["worktree", "add", "-q", "-b", "feat/hidden", path])
        // The repository says not to show untracked files; one is there anyway.
        try await temp.git(["config", "status.showUntrackedFiles", "no"])
        try "draft\n".write(toFile: path + "/draft.txt", atomically: true, encoding: .utf8)
        let plain = try await temp.git(["status", "--porcelain"], in: URL(fileURLWithPath: path))
        #expect(plain.stdout.isEmpty, "the setting should hide the file from a plain status")

        let tree = try #require(await WorktreeScanner.scan(roots: [temp.root.path]).first { $0.branch == "feat/hidden" })
        #expect(tree.isClean == false && tree.changedFiles == 1 && !tree.canRemove)
        await #expect(throws: WorktreeError.self) { try await WorktreeScanner.remove(path: tree.path, repository: tree.repository) }
        #expect(FileManager.default.fileExists(atPath: path + "/draft.txt"))
    }

    @Test func ignoredSecretsBlockRemovalButDependenciesDoNot() async throws {
        let temp = try TempRepo()
        defer { temp.remove() }
        try await temp.initialCommit()
        try ".env\nnode_modules/\n".write(to: temp.repo.appending(path: ".gitignore"), atomically: true, encoding: .utf8)
        try await temp.git(["add", ".gitignore"])
        try await temp.git(["commit", "-q", "-m", "ignore"])
        let path = temp.root.appending(path: "wt-env").path
        try await temp.git(["worktree", "add", "-q", "-b", "feat/env", path])
        try FileManager.default.createDirectory(atPath: path + "/node_modules/pkg", withIntermediateDirectories: true)
        try "x\n".write(toFile: path + "/node_modules/pkg/index.js", atomically: true, encoding: .utf8)

        var tree = try #require(await WorktreeScanner.scan(roots: [temp.root.path]).first { $0.branch == "feat/env" })
        #expect(tree.isClean == true, "node_modules alone is rebuildable")

        try "NAME=value\n".write(toFile: path + "/.env", atomically: true, encoding: .utf8)
        tree = try #require(await WorktreeScanner.scan(roots: [temp.root.path]).first { $0.branch == "feat/env" })
        #expect(tree.isClean == false && tree.ignoredAtRisk == 1 && !tree.canRemove)
        await #expect(throws: WorktreeError.self) { try await WorktreeScanner.remove(path: tree.path, repository: tree.repository) }
        #expect(FileManager.default.fileExists(atPath: path + "/.env"))
    }

    @Test func detachedWorktreesOnlyGoWhenTheirCommitIsHeld() async throws {
        let temp = try TempRepo()
        defer { temp.remove() }
        try await temp.initialCommit()
        let held = temp.root.appending(path: "wt-held").path
        let orphan = temp.root.appending(path: "wt-orphan").path
        try await temp.git(["worktree", "add", "-q", "--detach", held])
        try await temp.git(["worktree", "add", "-q", "--detach", orphan])
        // A commit made while detached: no branch or tag holds it.
        try "more\n".write(toFile: orphan + "/more.txt", atomically: true, encoding: .utf8)
        try await temp.git(["add", "more.txt"], in: URL(fileURLWithPath: orphan))
        try await temp.git(["commit", "-q", "-m", "detached work"], in: URL(fileURLWithPath: orphan))

        let trees = await WorktreeScanner.scan(roots: [temp.root.path])
        func resolved(_ p: String) -> String { URL(fileURLWithPath: p).resolvingSymlinksInPath().path }
        let heldTree = try #require(trees.first { resolved($0.path) == resolved(held) })
        let orphanTree = try #require(trees.first { resolved($0.path) == resolved(orphan) })
        #expect(heldTree.isDetached && heldTree.headIsReachable && heldTree.canRemove)
        #expect(orphanTree.isDetached && !orphanTree.headIsReachable && !orphanTree.canRemove && orphanTree.isClean == true)

        await #expect(throws: WorktreeError.self) { try await WorktreeScanner.remove(path: orphanTree.path, repository: orphanTree.repository) }
        #expect(FileManager.default.fileExists(atPath: orphan + "/more.txt"))
        try await WorktreeScanner.remove(path: heldTree.path, repository: heldTree.repository)
        #expect(!FileManager.default.fileExists(atPath: held))
    }
}
