import Foundation
import Testing
@testable import Telltale

@Suite("Worktrees")
struct WorktreeTests {
    @Test func parsesPorcelain() {
        let text = """
        worktree /Users/jane/Developer/shop
        HEAD 4be1c0d2e3f4a5b6c7d8e9f00112233445566778
        branch refs/heads/main

        worktree /Users/jane/Developer/shop/.claude/worktrees/agent-3f9c1a
        HEAD 9a01f2e3f4a5b6c7d8e9f00112233445566778899
        branch refs/heads/worktree-agent-3f9c1a
        locked agent session

        worktree /Users/jane/Developer/shop.worktrees/detached
        HEAD 71c3aa9f4a5b6c7d8e9f00112233445566778899a
        detached

        worktree /tmp/gone
        HEAD 0000000000000000000000000000000000000000
        branch refs/heads/feat/old
        prunable gitdir file points to non-existent location

        """
        let records = WorktreeParser.parse(text)
        #expect(records.count == 4)
        #expect(records[0].branch == "main")
        #expect(records[1].branch == "worktree-agent-3f9c1a")
        #expect(records[1].isLocked)
        #expect(records[2].isDetached && records[2].branch == nil)
        #expect(records[3].isPrunable && records[3].branch == "feat/old")
        #expect(WorktreeParser.parse("worktree /bare\nbare\n").first?.isBare == true)
    }

    @Test func parsesUpstreams() {
        let upstreams = WorktreeParser.upstreams("main|origin/main|\nfix/x|origin/fix/x|[gone]\nlocal||\nfeat/y|origin/feat/y|[ahead 2]\n")
        #expect(upstreams["main"]?.gone == false)
        #expect(upstreams["fix/x"]?.gone == true)
        #expect(upstreams["local"] == nil)
        #expect(upstreams["feat/y"]?.upstream == "origin/feat/y")
    }

    @Test func leftOverRules() {
        let now = Date.now
        var merged = Worktree(path: "/r/wt", repository: "/r", branch: "a", head: nil)
        merged.isClean = true
        merged.isMerged = true
        merged.lastCommit = now
        #expect(merged.isLeftOver(now: now))
        #expect(merged.canRemove)

        var dirtyMerged = merged
        dirtyMerged.isClean = false
        #expect(!dirtyMerged.isLeftOver(now: now))
        #expect(!dirtyMerged.canRemove)

        var gone = Worktree(path: "/r/wt2", repository: "/r", branch: "b", head: nil)
        gone.isClean = true
        gone.upstreamGone = true
        gone.lastCommit = now
        #expect(gone.isLeftOver(now: now))

        var old = Worktree(path: "/r/wt3", repository: "/r", branch: "c", head: nil)
        old.isClean = false
        old.lastCommit = now.addingTimeInterval(-15 * 86400)
        #expect(old.isLeftOver(now: now))
        #expect(old.leftOverReasons(now: now) == ["no commits for 15 days"])

        var fresh = Worktree(path: "/r/wt4", repository: "/r", branch: "d", head: nil)
        fresh.isClean = true
        fresh.lastCommit = now.addingTimeInterval(-86400)
        #expect(!fresh.isLeftOver(now: now))

        var agent = Worktree(path: "/r/.claude/worktrees/agent-1234", repository: "/r", branch: "e", head: nil)
        agent.isClean = false
        agent.lastCommit = now
        #expect(agent.isLeftOver(now: now))
        #expect(agent.isAgentWorktree)

        var locked = merged
        locked.isLocked = true
        #expect(!locked.canRemove)
    }

    @Test func confirmationNamesPathBranchAndSize() {
        let tree = Worktree(path: "/Users/jane/Developer/shop.worktrees/x", repository: "/Users/jane/Developer/shop", branch: "feat/x", head: nil)
        let text = WorktreesView.confirmation(for: tree, size: 1_150_000)
        #expect(text.contains("shop.worktrees/x"))
        #expect(text.contains("feat/x"))
        #expect(text.contains("GB"))
    }

    @Test func discoversRepositoriesWithoutWalkingIntoSkippedFolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "telltale-repos-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        for folder in ["a/.git", "b/c/.git", "node_modules/pkg/.git", ".hidden/x/.git", "d/e/f/g/h/i/.git"] {
            try fm.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        // A linked worktree has a .git file, not a folder.
        try fm.createDirectory(at: root.appending(path: "linked"), withIntermediateDirectories: true)
        try "gitdir: /elsewhere".write(to: root.appending(path: "linked/.git"), atomically: true, encoding: .utf8)
        let found = WorktreeScanner.repositories(under: [root.path], maxDepth: 4).map { $0.replacingOccurrences(of: root.path, with: "") }
        #expect(found.sorted() == ["/a", "/b/c"])
    }
}

@Suite("Shell startup")
struct ShellStartupTests {
    @Test func classifiesLines() {
        func kind(_ line: String) -> ShellLine.Kind? { ShellStartup.classify(line, number: 1)?.kind }
        #expect(kind(#"export PATH="$HOME/.bun/bin:$PATH""#) == .path)
        #expect(kind("path+=(~/.cargo/bin)") == .path)
        #expect(kind(#"eval "$(mise activate zsh)""#) == .initializer)
        #expect(kind(#"eval "$(/opt/homebrew/bin/brew shellenv)""#) == .initializer)
        #expect(kind("source ~/.zsh/prompt.zsh") == .source)
        #expect(kind(#"[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh""#) == .source)
        #expect(kind("alias ll='eza -la'") == .alias)
        #expect(kind("export EDITOR=nvim") == .export)
        #expect(kind("# export PATH=/x") == nil)
        #expect(kind("setopt autocd") == nil)
        #expect(kind("") == nil)
    }

    @Test func attributesTools() {
        #expect(ShellStartup.attribute(#"export BUN_INSTALL="$HOME/.bun""#) == "bun")
        #expect(ShellStartup.attribute(#"eval "$(rtk init zsh)""#) == "rtk")
        #expect(ShellStartup.attribute("export CLAUDE_CODE_MAX_OUTPUT_TOKENS=64000") == "Claude Code")
        #expect(ShellStartup.attribute(#"export PATH="$HOME/.cargo/bin:$PATH""#) == "Rust")
        #expect(ShellStartup.attribute("alias b='bundle exec'") == nil)
    }

    @Test func redactsSecrets() {
        let line = ShellStartup.classify(#"export OPENAI_API_KEY="sk-proj-abcdefghijklmnop1234567890""#, number: 3)
        #expect(line?.text == "export OPENAI_API_KEY=••••")
        let random = ShellStartup.classify("export SERVICE_X=Zx8kQ2mP9vL4tR7wY1nB5cH3", number: 4)
        #expect(random?.text == "export SERVICE_X=••••")
        let plain = ShellStartup.classify("export NVM_DIR=\"$HOME/.nvm\"", number: 5)
        #expect(plain?.text == "export NVM_DIR=\"$HOME/.nvm\"")
        // In a file named like a secrets file, every value is hidden.
        let file = ShellStartup.file(path: "/Users/jane/.zsh/secrets.zsh", text: "export MY_SERVICE=plainvalue\n", modified: nil)
        #expect(file.lines.first?.text == "export MY_SERVICE=••••")
    }

    @Test func resolvesSourcedFiles() {
        let home = "/Users/jane"
        #expect(ShellStartup.sourcedPath("source ~/.zsh/prompt.zsh", home: home) == "/Users/jane/.zsh/prompt.zsh")
        #expect(ShellStartup.sourcedPath(#". "$HOME/.cargo/env""#, home: home) == "/Users/jane/.cargo/env")
        #expect(ShellStartup.sourcedPath(#"[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh""#, home: home) == nil)
        #expect(ShellStartup.sourcedPath("source /opt/x/*.zsh", home: home) == nil)
    }

    @Test func readsAFakeHome() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "telltale-shell-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appending(path: ".zsh"), withIntermediateDirectories: true)
        try "export PATH=\"$HOME/.bun/bin:$PATH\"\nsource ~/.zsh/extra.zsh\n".write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        try "alias g=git\n".write(to: home.appending(path: ".zsh/extra.zsh"), atomically: true, encoding: .utf8)
        let files = await ShellStartupReader.read(home: home.path)
        #expect(files.map { ($0.path as NSString).lastPathComponent } == [".zshrc", "extra.zsh"])
        #expect(files[1].sourcedBy == home.appending(path: ".zshrc").path)
        #expect(files[1].lines.first?.kind == .alias)
    }
}

@Suite("Activity")
struct ActivityTests {
    private func print(_ title: String, _ category: ActivityCategory = .mcpServer, hash: String = "1", state: String? = nil, lines: [String]? = nil) -> ActivityPrint {
        ActivityPrint(title: title, category: category, hash: hash, state: state, target: "t", detail: "Claude Code", lines: lines)
    }

    @Test func firstRunRecordsABaselineAndOneStartEvent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let (snapshot, events) = ActivityDiff.apply(ActivitySnapshot(), source: .agents, prints: ["a": print("a")], now: now)
        #expect(events.map(\.change) == [.started])
        #expect(snapshot.started == now)
        // A source seen for the first time later is a baseline too, with no events.
        let (_, later) = ActivityDiff.apply(snapshot, source: .worktrees, prints: ["w": print("w", .worktree)], now: now)
        #expect(later.isEmpty)
    }

    @Test func addRemoveChangeAndState() {
        let now = Date.now
        var snapshot = ActivityDiff.apply(ActivitySnapshot(), source: .agents, prints: ["a": print("a"), "b": print("b", .hook, state: "on")], now: now).0
        let next: [String: ActivityPrint] = ["b": print("b", .hook, hash: "2", state: "off"), "c": print("c", .skill)]
        let events: [ActivityEvent]
        (snapshot, events) = ActivityDiff.apply(snapshot, source: .agents, prints: next, now: now)
        #expect(Set(events.map { "\($0.change.rawValue):\($0.title)" }) == ["turnedOff:b", "changed:b", "added:c", "removed:a"])
        #expect(events.first { $0.change == .added }?.category == .skill)
        // Nothing changed: nothing recorded.
        #expect(ActivityDiff.apply(snapshot, source: .agents, prints: next, now: now).1.isEmpty)
    }

    @Test func routinesAndCronReadAsScheduleChanges() {
        let old = ["r": print("Backup", .routine, hash: "x"), "c": print("job", .cronJob, hash: "1")]
        let new = ["r": print("Backup", .routine, hash: "y"), "c": print("job", .cronJob, hash: "2")]
        let events = ActivityDiff.diff(old: old, new: new, now: .now)
        #expect(events.map(\.change) == [.scheduleChanged, .scheduleChanged])
    }

    @Test func shellFileChangesListLines() {
        let old = ["z": print("~/.zshrc", .shellFile, hash: "1", lines: ["eval \"$(starship init zsh)\"", "alias g=git"])]
        let new = ["z": print("~/.zshrc", .shellFile, hash: "2", lines: ["alias g=git", "export OPENAI_API_KEY=••••"])]
        let events = ActivityDiff.diff(old: old, new: new, now: .now)
        #expect(events.count == 1)
        #expect(events[0].addedLines == ["export OPENAI_API_KEY=••••"])
        #expect(events[0].removedLines == ["eval \"$(starship init zsh)\""])
    }

    @Test func datesComeFromFileTimesButNeverTheFuture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var past = print("p")
        past.modified = now.addingTimeInterval(-3600)
        var future = print("f")
        future.modified = now.addingTimeInterval(3600)
        let events = ActivityDiff.diff(old: [:], new: ["p": past, "f": future], now: now)
        #expect(events.first { $0.title == "p" }?.date == now.addingTimeInterval(-3600))
        #expect(events.first { $0.title == "f" }?.date == now)
    }

    @Test func capKeepsTheNewest() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let events = (0..<30).map { ActivityEvent(date: base.addingTimeInterval(Double($0)), change: .added, category: .skill, title: "s\($0)") }
        let merged = ActivityDiff.merge(Array(events.prefix(20)), Array(events.suffix(10)), cap: 25)
        #expect(merged.count == 25)
        #expect(merged.first?.title == "s29")
        #expect(merged.last?.title == "s5")
    }

    @Test func storeWritesOffMainAndReloads() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "telltale-activity-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivityStore(directory: directory, cap: 50)
        let first = try await store.record(.agents) { ["a": ActivityPrint(title: "a", category: .hook, hash: "1")] }
        #expect(first.new.map(\.change) == [.started])
        let second = try await store.record(.agents) { ["a": ActivityPrint(title: "a", category: .hook, hash: "1"), "b": ActivityPrint(title: "b", category: .hook, hash: "1")] }
        #expect(second.new.map(\.title) == ["b"])
        let reloaded = ActivityStore(directory: directory, cap: 50)
        #expect(await reloaded.loadEvents().count == 2)
        // The same prints after a reload compare equal: no new events.
        let third = try await reloaded.record(.agents) { ["a": ActivityPrint(title: "a", category: .hook, hash: "1", modified: .now), "b": ActivityPrint(title: "b", category: .hook, hash: "1")] }
        #expect(third.new.isEmpty)
    }

    @Test func printsNeverHoldSecretValues() {
        let server = FootprintParser.mcpServer(name: "x", config: ["command": "x", "env": ["API_KEY": "sk-live-FAKEFAKEFAKEFAKE"], "args": ["--token", "FAKEFAKEFAKEFAKE1234"]],
                                               tool: "claude-code", path: "/p", scope: nil, modified: nil)
        let tool = AgentTool(id: "claude-code", name: "Claude Code", home: "/h", items: [server])
        let prints = ActivityPrint.agents([tool])
        let data = try? JSONEncoder().encode(prints)
        let text = String(decoding: data ?? Data(), as: UTF8.self)
        #expect(!text.contains("FAKEFAKE"))
        #expect(!server.fingerprint.contains("FAKEFAKE"))
    }
}
