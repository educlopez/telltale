import Foundation
import Testing
@testable import Telltale

/// Argument building, prompts, redaction, reply parsing, and the runner with fake CLIs:
/// shell scripts in a temporary folder. No test here calls a real AI.
@Suite("AI through CLIs")
struct AIAssistTests {
    // MARK: Command lines

    @Test func claudeArgumentsAreNonInteractiveToolFreeAndIsolated() {
        let flags: Set = ["--safe-mode", "--no-session-persistence", "--disable-slash-commands"]
        let args = AICommandLine.arguments(for: .claude, flags: flags, workingDirectory: "/tmp/w", outputFile: "/tmp/o")
        #expect(args.first == "-p")
        #expect(args.adjacent("--tools", ""))
        #expect(args.adjacent("--setting-sources", ""))
        #expect(args.adjacent("--permission-mode", "dontAsk"))
        #expect(args.contains("--strict-mcp-config"))
        #expect(args.contains("--safe-mode") && args.contains("--no-session-persistence"))
        #expect(!args.contains("--dangerously-skip-permissions"))
        // An older version without the optional flags still gets the safety ones.
        let old = AICommandLine.arguments(for: .claude, flags: [], workingDirectory: "/tmp/w", outputFile: "/tmp/o")
        #expect(!old.contains("--safe-mode"))
        #expect(old.adjacent("--tools", "") && old.contains("--strict-mcp-config"))
    }

    @Test func codexArgumentsUseExecWithAReadOnlySandboxAndStdin() {
        let flags: Set = ["--ephemeral", "--ignore-user-config", "--ignore-rules"]
        let args = AICommandLine.arguments(for: .codex, flags: flags, workingDirectory: "/tmp/w", outputFile: "/tmp/o")
        #expect(args.first == "exec")
        #expect(args.adjacent("--sandbox", "read-only"))
        #expect(args.contains("--skip-git-repo-check") && args.contains("--ephemeral"))
        #expect(args.adjacent("-C", "/tmp/w"))
        #expect(args.adjacent("-o", "/tmp/o"))
        #expect(args.last == "-")
        #expect(!args.contains("danger-full-access") && !args.contains("--dangerously-bypass-approvals-and-sandbox"))
    }

    @Test func grokAndGeminiArguments() {
        let grok = AICommandLine.arguments(for: .grok, flags: ["--no-memory", "--max-turns", "--disable-web-search"], workingDirectory: "/tmp/w", outputFile: "/tmp/o")
        #expect(grok.last == "-p")
        #expect(grok.adjacent("--cwd", "/tmp/w"))
        #expect(grok.adjacent("--max-turns", "1"))
        #expect(grok.adjacent("--permission-mode", "dontAsk"))
        #expect(!grok.contains("--always-approve"))
        // Gemini flags are added only when its help lists them.
        #expect(AICommandLine.arguments(for: .gemini, flags: [], workingDirectory: "/tmp/w", outputFile: "/tmp/o").isEmpty)
        let gemini = AICommandLine.arguments(for: .gemini, flags: ["--approval-mode"], workingDirectory: "/tmp/w", outputFile: "/tmp/o")
        #expect(gemini == ["--approval-mode", "default"])
    }

    @Test func parsesHelpFlagsAndVersions() {
        let help = """
          --tools <tools...>                    Built-in tools to make available
          --safe-mode                           Start with all customizations
          -p, --print                           Print response and exit
        """
        #expect(AICommandLine.flags(inHelp: help) == ["--tools", "--safe-mode", "--print"])
        #expect(AICommandLine.version(from: "2.1.341 (Claude Code)\n") == "2.1.341")
        #expect(AICommandLine.version(from: "codex-cli 0.175.0") == "0.175.0")
        #expect(AICommandLine.version(from: "grok 1.0.106 (f5c6f2a85b5a) [stable]") == "1.0.106")
        #expect(AICommandLine.version(from: "no version here") == nil)
    }

    @Test func findsAnExecutableInSearchFolders() throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = try Scratch.script(in: folder, name: "fakecli", body: "echo hi")
        #expect(AICommandLine.find("fakecli", in: ["/nonexistent", folder.path]) == tool)
        #expect(AICommandLine.find("missing-cli", in: [folder.path]) == nil)
        let directories = AICommandLine.searchDirectories(home: "/Users/jane")
        #expect(directories.contains("/Users/jane/.local/bin") && directories.contains("/opt/homebrew/bin"))
    }

    // MARK: Redaction

    @Test func secretsInPlistEnvironmentNeverReachThePrompt() {
        let plist: [String: Any] = [
            "Label": "com.jane.sync",
            "ProgramArguments": ["/Users/jane/bin/sync.sh", "--token", Fixture.githubToken, "--verbose"],
            "EnvironmentVariables": [
                "OPENAI_API_KEY": Fixture.shortSecret,
                "MY_SETTING": Fixture.apiKey,
                "PATH": "/opt/homebrew/bin:/usr/bin",
                "PASSWORD": 123456789,
            ],
            "StartInterval": 3600,
        ]
        let text = AIPrompt.plistText(plist, home: "/Users/jane")
        for secret in [Fixture.shortSecret, Fixture.apiKey, Fixture.githubToken] {
            #expect(!text.contains(secret))
        }
        #expect(text.contains("OPENAI_API_KEY") && text.contains("MY_SETTING"))
        #expect(text.contains("/opt/homebrew/bin:/usr/bin"))
        #expect(text.contains("~/bin/sync.sh") && !text.contains("/Users/jane"))
        #expect(text.contains("<integer>3600</integer>"))
        #expect(!text.contains("123456789"))

        let prompt = AIPrompt.diagnose(name: "Sync", plist: text, exitCode: 1, explanation: ExitCodeExplanation.explain(1),
                                       logs: [("the error log", AIPrompt.tail("ok\nAuthorization: Bearer \(Fixture.bearer)\n", count: 60, home: "/Users/jane"))])
        for secret in [Fixture.shortSecret, Fixture.apiKey, Fixture.githubToken, Fixture.bearer] {
            #expect(!prompt.contains(secret))
        }
        #expect(prompt.contains("Last exit code: 1"))
    }

    @Test func logTailKeepsTheLastLinesRedacted() {
        let log = (1...100).map { "line \($0)" }.joined(separator: "\n") + "\nAPI_KEY=\(Fixture.apiKey)\n\n"
        let lines = AIPrompt.tail(log, count: 60, home: "/Users/jane")
        #expect(lines.count == 60)
        #expect(lines.first == "line 42")
        #expect(lines.last == "API_KEY=\(Redaction.mask)")
    }

    @Test func cleanupEntriesAreRedacted() {
        let store = AgentStore(isDemo: true)
        store.setPreviewItems(DemoData.items)
        let entries = store.cleanupEntries
        #expect(!entries.isEmpty)
        // Opaque ids: no label or path in the id itself.
        #expect(entries.allSatisfy { $0.id.wholeMatch(of: /[rw][0-9]+/) != nil })
        #expect(Set(entries.map(\.id)).count == entries.count)
        let prompt = AIPrompt.cleanUp(entries: entries)
        #expect(prompt.contains("r1"))
    }

    // MARK: Replies

    @Test func decodesAValidRoutineReply() throws {
        let reply = """
        ```json
        {"name": "Back Up Photos", "label": "com.jane.back-up-photos", "command": "rsync -a ~/Pictures /Volumes/B", "program": null,
         "schedule": {"calendar": [{"minute": 30, "hour": 7, "day": null, "weekday": 1, "month": null}], "intervalSeconds": null, "runAtLoad": true}}
        ```
        """
        let suggestion = try RoutineSuggestion.decode(reply)
        #expect(suggestion.name == "Back Up Photos")
        #expect(suggestion.label == "com.jane.back-up-photos")
        #expect(suggestion.action == .command("rsync -a ~/Pictures /Volumes/B"))
        #expect(suggestion.triggers.calendar == [CalendarSlot(minute: 30, hour: 7, weekday: 1)])
        #expect(suggestion.triggers.runAtLoad)
    }

    @Test func replacesAPlaceholderLabelAndAcceptsAnInterval() throws {
        let reply = #"{"name": "Tidy Downloads", "label": "com.user.tidy", "command": null, "program": "/usr/local/bin/tidy.sh", "schedule": {"calendar": [], "intervalSeconds": 3600, "runAtLoad": false}}"#
        let suggestion = try RoutineSuggestion.decode(reply)
        #expect(suggestion.label == RoutineLabel.suggested(for: "Tidy Downloads"))
        #expect(suggestion.action == .file("/usr/local/bin/tidy.sh"))
        #expect(suggestion.triggers.interval == 3600)
    }

    @Test func rejectsInvalidRoutineReplies() {
        let schedule = #""schedule": {"calendar": [{"minute": 0, "hour": 9}], "intervalSeconds": null, "runAtLoad": false}"#
        let cases = [
            "Sure! I can help with that.",
            "{not json}",
            #"{"name": "X", "label": "com.a.x", "command": "echo", "program": "/bin/ls", \#(schedule)}"#,
            #"{"name": "X", "label": "com.a.x", "command": null, "program": null, \#(schedule)}"#,
            #"{"name": "X", "label": "com.a.x", "command": null, "program": "relative/path.sh", \#(schedule)}"#,
            #"{"name": "", "label": "com.a.x", "command": "echo", "program": null, \#(schedule)}"#,
            #"{"name": "X", "label": "com.a.x", "command": "echo", "program": null, "schedule": {"calendar": [{"minute": 0, "hour": 25}]}}"#,
            #"{"name": "X", "label": "com.a.x", "command": "echo", "program": null, "schedule": {"calendar": [], "intervalSeconds": 5}}"#,
            #"{"name": "X", "label": "com.a.x", "command": "echo", "program": null, "schedule": {"calendar": [], "intervalSeconds": 9223372036854775807}}"#,
            #"{"name": "X", "label": "com.a.x", "command": "echo", "program": null, "schedule": {"calendar": []}}"#,
        ]
        for reply in cases {
            #expect(throws: AIError.self, "\(reply)") { try RoutineSuggestion.decode(reply) }
        }
    }

    @Test func cleanupSuggestionsKeepOnlyKnownItems() throws {
        let entries = [
            CleanupEntry(id: "routine:com.a.sync", summary: "routine Sync", selection: "com.a.sync", name: "Sync"),
            CleanupEntry(id: "worktree:~/code/app-wt", summary: "worktree", selection: SectionID.worktrees, name: "app-wt"),
        ]
        let reply = #"""
        {"suggestions": [
          {"id": "routine:com.a.sync", "title": "Turn off this routine", "reason": "It failed 12 times."},
          {"id": "routine:com.unknown.thing", "title": "Delete it", "reason": "Made up."},
          {"id": "worktree:~/code/app-wt", "title": "Remove this worktree", "reason": "Its branch was merged."}
        ]}
        """#
        let suggestions = try CleanupSuggestion.decode(reply, entries: entries)
        #expect(suggestions.map(\.entryID) == ["routine:com.a.sync", "worktree:~/code/app-wt"])
        #expect(suggestions[1].selection == SectionID.worktrees)
        #expect(throws: AIError.self) { try CleanupSuggestion.decode("no", entries: entries) }
    }

    @Test func splitsAnswersIntoProseAndCodeBlocks() {
        let blocks = AIResultSheet.blocks("Cause: PATH.\n\n```xml\n<key>PATH</key>\n<string>/usr/bin</string>\n```\nThen reload.")
        #expect(blocks.map(\.isCode) == [false, true, false])
        #expect(blocks[1].text == "<key>PATH</key>\n<string>/usr/bin</string>")
        #expect(blocks[2].text == "Then reload.")
    }

    // MARK: Runner, with fake CLIs

    @Test func sendsThePromptOnStdinInAnEmptyFolder() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = folder.appending(path: "seen")
        // Records its argv, its folder and how many files are in it, and echoes stdin back with a prefix.
        let cli = try Scratch.script(in: folder, name: "fake-ai", body: """
        printf '%s\\n' "$@" > '\(seen.path)/argv'
        pwd -P > '\(seen.path)/cwd'
        ls -A | wc -l | tr -d ' ' > '\(seen.path)/count'
        printf 'ANSWER: '
        cat
        """)
        try FileManager.default.createDirectory(at: seen, withIntermediateDirectories: true)
        let prompt = "Explain this routine. A long prompt line that must not be in argv."
        let answer = try await AIRunner.ask(executable: cli, prompt: prompt, timeout: .seconds(20)) { work, _ in ["--flag", work] }
        #expect(answer == "ANSWER: \(prompt)")
        let argv = try String(contentsOf: seen.appending(path: "argv"), encoding: .utf8)
        #expect(!argv.contains("long prompt"))
        let cwd = try String(contentsOf: seen.appending(path: "cwd"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(cwd.contains("telltale-ai-") && cwd.hasSuffix("/work"))
        #expect(try String(contentsOf: seen.appending(path: "count"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == "0")
        // The run's folder is removed afterwards.
        #expect(!FileManager.default.fileExists(atPath: cwd))
    }

    @Test func prefersTheOutputFileWhenTheCLIWritesOne() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cli = try Scratch.script(in: folder, name: "fake-codex", body: """
        echo "progress noise"
        printf 'final answer' > "$2"
        """)
        let answer = try await AIRunner.ask(executable: cli, prompt: "hi", timeout: .seconds(20)) { _, output in ["-o", output] }
        #expect(answer == "final answer")
    }

    @Test func nonZeroExitSurfacesStderr() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cli = try Scratch.script(in: folder, name: "fake-fail", body: """
        echo "partial"
        echo "error: not logged in, token=\(Fixture.apiKey)" >&2
        exit 3
        """)
        do {
            _ = try await AIRunner.ask(executable: cli, prompt: "hi", timeout: .seconds(20)) { _, _ in [] }
            Issue.record("expected a failure")
        } catch let AIError.failed(status, message) {
            #expect(status == 3)
            #expect(message.contains("not logged in"))
            #expect(!message.contains(Fixture.apiKey))
        }
    }

    @Test func emptyAnswerIsAnError() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cli = try Scratch.script(in: folder, name: "fake-empty", body: "cat > /dev/null")
        await #expect(throws: AIError.emptyReply) {
            _ = try await AIRunner.ask(executable: cli, prompt: "hi", timeout: .seconds(20)) { _, _ in [] }
        }
    }

    @Test func timesOutAndStopsTheProcess() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pidFile = folder.appending(path: "pid")
        let cli = try Scratch.script(in: folder, name: "fake-slow", body: "echo $$ > '\(pidFile.path)'\nexec sleep 30")
        let start = ContinuousClock.now
        await #expect(throws: AIError.timedOut(1)) {
            _ = try await AIRunner.ask(executable: cli, prompt: "hi", timeout: .seconds(1)) { _, _ in [] }
        }
        #expect(ContinuousClock.now - start < .seconds(10))
        try await Self.expectGone(pidFile)
    }

    @Test func cancellingTheTaskStopsTheProcess() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pidFile = folder.appending(path: "pid")
        let cli = try Scratch.script(in: folder, name: "fake-hang", body: "echo $$ > '\(pidFile.path)'\nexec sleep 30")
        let task = Task {
            try await AIRunner.ask(executable: cli, prompt: "hi", timeout: .seconds(60)) { _, _ in [] }
        }
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: pidFile.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: AIError.cancelled) { _ = try await task.value }
        #expect(ContinuousClock.now - start < .seconds(10))
        try await Self.expectGone(pidFile)
    }

    @Test func cancelledBeforeStartNeverLaunches() async throws {
        let folder = try Scratch.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let marker = folder.appending(path: "ran")
        let cli = try Scratch.script(in: folder, name: "fake-never", body: "touch '\(marker.path)'")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await AIRunner.ask(executable: cli, prompt: "hi") { _, _ in [] }
        }
        await #expect(throws: (any Error).self) { _ = try await task.value }
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    /// The fake CLI's process is gone within a few seconds.
    private static func expectGone(_ pidFile: URL) async throws {
        let pid = try #require(Int32(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        var alive = true
        for _ in 0..<50 where alive {
            alive = kill(pid, 0) == 0
            if alive { try await Task.sleep(for: .milliseconds(100)) }
        }
        #expect(!alive, "process \(pid) is still running")
    }
}

private extension Array where Element == String {
    /// `value` comes right after `flag`.
    func adjacent(_ flag: String, _ value: String) -> Bool {
        guard let index = firstIndex(of: flag), index + 1 < count else { return false }
        return self[index + 1] == value
    }
}

/// Temporary folders and executable shell scripts that stand in for a CLI.
enum Scratch {
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "telltale-ai-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    static func script(in folder: URL, name: String, body: String) throws -> String {
        let url = folder.appending(path: name)
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }
}

/// Secret-shaped strings built at run time, so no scanner flags the repository.
private enum Fixture {
    static let apiKey = ["sk", String(repeating: "q", count: 20)].joined(separator: "-")
    static let githubToken = ["ghp", String(repeating: "r", count: 22)].joined(separator: "_")
    static let bearer = String(repeating: "t", count: 19)
    static let shortSecret = String(repeating: "v", count: 7)
}
