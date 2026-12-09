import Foundation

// MARK: Providers

/// A coding-agent CLI the user already has. Telltale ships no model and no API key: it runs one of these.
nonisolated enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case claude, codex, grok, gemini

    var id: Self { self }

    /// The executable name looked for on disk.
    var executable: String { rawValue }

    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .grok: "Grok"
        case .gemini: "Gemini CLI"
        }
    }

    /// Who receives what the CLI sends.
    var company: String {
        switch self {
        case .claude: "Anthropic"
        case .codex: "OpenAI"
        case .grok: "xAI"
        case .gemini: "Google"
        }
    }

    /// The help that lists the flags Telltale uses. Codex keeps them on its `exec` subcommand.
    var helpArguments: [String] { self == .codex ? ["exec", "--help"] : ["--help"] }
}

/// A CLI found on this Mac, with the flags its `--help` lists.
nonisolated struct DetectedCLI: Identifiable, Equatable, Sendable {
    var id: AIProvider { provider }
    let provider: AIProvider
    let path: String
    let version: String?
    /// Every `--flag` the help mentions. Empty when the help could not be read.
    var flags: Set<String> = []

    /// "Claude Code 2.1.341".
    var displayName: String { version.map { "\(provider.title) \($0)" } ?? provider.title }
}

// MARK: Command lines

/// Builds the argument list for each CLI. One place, so every invocation is checked by the same tests.
///
/// Every invocation: non-interactive print mode, the prompt on stdin (never in argv, where `ps` shows it
/// and the length is limited), no tools or read-only, run inside a fresh empty folder.
nonisolated enum AICommandLine {
    /// Every `--flag` in a help text.
    static func flags(inHelp text: String) -> Set<String> {
        Set(text.matches(of: /--[a-zA-Z][a-zA-Z0-9-]*/).map { String($0.output) })
    }

    /// The first dotted version number in `--version` output: "2.1.341 (Claude Code)", "codex-cli 0.175.0".
    static func version(from output: String) -> String? {
        output.firstMatch(of: /\d+(\.\d+)+/).map { String($0.output.0) }
    }

    /// - Parameters:
    ///   - flags: what the CLI's help lists; optional hardening flags are added only when listed,
    ///     so an older version does not fail on a flag it does not know.
    ///   - workingDirectory: an empty folder made for this one run.
    ///   - outputFile: where a CLI that can write its last message to a file puts it.
    static func arguments(for provider: AIProvider, flags: Set<String>, workingDirectory: String, outputFile: String) -> [String] {
        func optional(_ flag: String, _ extra: [String] = []) -> [String] { flags.contains(flag) ? [flag] + extra : [] }
        switch provider {
        case .claude:
            // -p reads the prompt from stdin. --tools "" removes every built-in tool. --setting-sources ""
            // skips the user's, project and local settings (hooks, plugins, permissions), and
            // --strict-mcp-config with no --mcp-config loads no MCP server. dontAsk denies anything
            // that would ask. --safe-mode also leaves out CLAUDE.md, skills and plugins.
            return ["-p", "--output-format", "text", "--tools", "", "--setting-sources", "", "--strict-mcp-config", "--permission-mode", "dontAsk"]
                + optional("--safe-mode")
                + optional("--disable-slash-commands")
                + optional("--no-session-persistence")
        case .codex:
            // `exec` is the non-interactive mode; "-" reads the prompt from stdin. The read-only sandbox
            // stops any file write, and the shell tool is turned off on top of it.
            return ["exec", "--sandbox", "read-only", "--skip-git-repo-check", "--color", "never", "--disable", "shell_tool"]
                + optional("--ephemeral")
                + optional("--ignore-user-config")
                + optional("--ignore-rules")
                + ["-C", workingDirectory, "-o", outputFile, "-"]
        case .grok:
            // -p with no words reads the prompt from stdin. One turn, no web, no memory, no subagents,
            // and dontAsk refuses any tool that would need approval.
            return ["--output-format", "plain", "--cwd", workingDirectory, "--permission-mode", "dontAsk"]
                + optional("--disable-web-search")
                + optional("--no-memory")
                + optional("--no-subagents")
                + optional("--no-plan")
                + optional("--max-turns", ["1"])
                + ["-p"]
        case .gemini:
            // Gemini runs non-interactively when stdin is not a terminal. Default approval refuses
            // tools that need approval in that mode; no extensions are loaded.
            return optional("--output-format", ["text"])
                + optional("--approval-mode", ["default"])
                + optional("--extensions", ["none"])
        }
    }

    /// Where a GUI app, which starts with a minimal PATH, finds CLIs that installers put in the user's shell PATH.
    static func searchDirectories(home: String, fileManager: FileManager = .default) -> [String] {
        var directories = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin",
            "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.claude/local", "\(home)/.grok/bin",
            "\(home)/Library/pnpm", "\(home)/.yarn/bin",
        ]
        // nvm: newest Node first. One directory listing, so it stays cheap.
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? fileManager.contentsOfDirectory(atPath: nvm) {
            directories += versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { "\(nvm)/\($0)/bin" }
        }
        return directories
    }

    static func find(_ name: String, in directories: [String], fileManager: FileManager = .default) -> String? {
        directories.lazy.map { "\($0)/\(name)" }.first { fileManager.isExecutableFile(atPath: $0) }
    }
}

// MARK: Prompts

/// What each action sends. Everything that comes from the Mac goes through `Redaction` first,
/// and the home folder is written as "~".
nonisolated enum AIPrompt {
    static let logLines = 60

    private static let rules = """
    Rules: answer in plain English with short sentences. Do not use any tools, do not run commands, \
    and do not read or write files: everything you need is below. Values shown as \(Redaction.mask) were \
    hidden on purpose; never guess them. You cannot change anything on this Mac; the user decides.
    """

    // MARK: Redaction

    /// A plist as XML text, with secret values hidden: environment variables whose name or value looks
    /// secret, secret-named keys anywhere, secret flags in ProgramArguments, and tokens in any string.
    static func plistText(_ plist: [String: Any], home: String) -> String {
        let redacted = redact(plist, key: nil, inEnvironment: false)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: redacted, format: .xml, options: 0) else { return "" }
        let text = String(decoding: data, as: UTF8.self)
        // The XML header and DTD are noise for the model.
        let body = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix("<?xml") && !$0.hasPrefix("<!DOCTYPE") }
            .joined(separator: "\n")
        return abbreviateHome(body, home: home)
    }

    private static func redact(_ value: Any, key: String?, inEnvironment: Bool) -> Any {
        // A secret-named key is masked whatever its value is: string, number, data or nested.
        if let key, Redaction.isSecretName(key) { return Redaction.mask }
        switch value {
        case let dict as [String: Any]:
            let isEnvironment = key == "EnvironmentVariables"
            return dict.reduce(into: [String: Any]()) { result, entry in
                result[entry.key] = redact(entry.value, key: entry.key, inEnvironment: isEnvironment)
            }
        case let array as [Any]:
            if key == "ProgramArguments", let strings = array as? [String] {
                return Redaction.redactArguments(strings)
            }
            return array.map { redact($0, key: key, inEnvironment: inEnvironment) }
        case let string as String:
            if let key, Redaction.isSecretName(key) || (inEnvironment && Redaction.looksLikeSecret(string)) {
                return Redaction.mask
            }
            return Redaction.redactCommand(string)
        default:
            return value
        }
    }

    /// One log line or a free-text input, redacted.
    static func redactLine(_ line: String, home: String) -> String {
        abbreviateHome(Redaction.redactCommand(line), home: home)
    }

    /// The last `count` lines of a log, each redacted. Blank lines at the end are dropped.
    static func tail(_ text: String, count: Int, home: String) -> [String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return lines.suffix(count).map { redactLine($0, home: home) }
    }

    static func abbreviateHome(_ text: String, home: String) -> String {
        guard !home.isEmpty, home != "/" else { return text }
        return text.replacingOccurrences(of: home, with: "~")
    }

    // MARK: Actions

    /// Explain: what a routine does and when, from its plist.
    static func explain(kind: String, name: String, details: String) -> String {
        """
        You are helping a Mac user understand one of their scheduled jobs. \(rules)

        Explain what this \(kind) “\(name)” does and when it runs, in at most 120 words. \
        Start with one sentence that says what it does. Then say when it runs. \
        Mention anything that could surprise the user, such as running as root or at every login.

        \(details)
        """
    }

    /// Diagnose: likely cause and a fix, from the plist, exit code and log tail.
    static func diagnose(name: String, plist: String, exitCode: Int?, explanation: String?, logs: [(name: String, lines: [String])]) -> String {
        var parts = [
            """
            You are helping a Mac user fix a launchd routine (a LaunchAgent) that fails. \(rules)

            Give the most likely cause in one or two sentences, then a suggested fix as short steps. \
            If the fix is a change to the plist, show only the changed keys as plist XML in a code block; \
            the user will review it and apply it themselves. Keep it under 200 words.

            Routine: “\(name)”
            """,
        ]
        if let exitCode {
            parts.append("Last exit code: \(exitCode)" + (explanation.map { " (\($0))" } ?? ""))
        } else if let explanation {
            parts.append("Problem: \(explanation)")
        }
        parts.append("Plist:\n```xml\n\(plist)\n```")
        for log in logs {
            parts.append(log.lines.isEmpty ? "\(log.name): empty." : "Last lines of \(log.name):\n```\n\(log.lines.joined(separator: "\n"))\n```")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Create: strict JSON matching `RoutineSuggestion`.
    static func create(description: String) -> String {
        """
        You turn a Mac user’s description into a launchd routine for Telltale’s New Routine sheet. \(rules)

        Reply with exactly one JSON object and nothing else: no prose, no Markdown, no code fence. Schema:
        \(RoutineSuggestion.schema)

        Use "command" for a shell command line (it runs with /bin/zsh -lc), or "program" for an absolute path \
        to a script or app. Set exactly one of them and the other to null. For a schedule, give either \
        "calendar" entries or "intervalSeconds". Weekday 0 is Sunday. A null calendar field means every.

        Description: \(description)
        """
    }

    /// Clean up: suggestions from a redacted list of routines and worktrees.
    static func cleanUp(entries: [CleanupEntry]) -> String {
        """
        You help a Mac user tidy up the automation on their Mac. \(rules)

        Below is a list of their launchd routines and git worktrees, one per line, each with an id. \
        Suggest at most 8 things worth a look: routines that keep failing, routines that have not run \
        for a long time, worktrees that are left over. Skip anything that looks fine.

        Reply with exactly one JSON object and nothing else: no prose, no Markdown, no code fence. Schema:
        {"suggestions": [{"id": "an id from the list", "title": "a short action, such as Turn off this routine", "reason": "one sentence"}]}
        Use only ids from the list. An empty list is a fine answer.

        \(entries.map { "- id: \($0.id) | \($0.summary)" }.joined(separator: "\n"))
        """
    }
}

// MARK: Results

/// Pulls the JSON object out of a reply that may still carry a code fence or a sentence around it.
nonisolated enum AIOutput {
    static func jsonObject(in text: String) -> Data? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return Data(text[start...end].utf8)
    }
}

/// What Create asks the CLI for, decoded and checked before it fills the New Routine sheet.
nonisolated struct RoutineSuggestion: Equatable, Sendable {
    let name: String
    let label: String
    let action: RoutineDraft.Action
    let triggers: Triggers

    static let schema = """
    {"name": "short title, such as Back Up Photos", \
    "label": "reverse-DNS launchd label, such as com.user.back-up-photos", \
    "command": "shell command line or null", \
    "program": "absolute path to a script or app, or null", \
    "schedule": {"calendar": [{"minute": 0-59 or null, "hour": 0-23 or null, "day": 1-31 or null, "weekday": 0-6 or null, "month": 1-12 or null}], \
    "intervalSeconds": integer of at least 60, or null, \
    "runAtLoad": true or false}}
    """

    private struct Wire: Decodable {
        struct Slot: Decodable { var minute: Int?; var hour: Int?; var day: Int?; var weekday: Int?; var month: Int? }
        struct Schedule: Decodable { var calendar: [Slot]?; var intervalSeconds: Int?; var runAtLoad: Bool? }
        var name: String
        var label: String?
        var command: String?
        var program: String?
        var schedule: Schedule
    }

    /// Decodes and validates a reply. Throws `AIError.invalidReply` with the reason; nothing is filled then.
    /// The longest interval a suggestion may use: 30 days.
    static let maxIntervalSeconds = 30 * 24 * 3600

    static func decode(_ text: String) throws -> RoutineSuggestion {
        guard let data = AIOutput.jsonObject(in: text) else { throw AIError.invalidReply("The reply had no JSON in it.") }
        let wire: Wire
        do {
            wire = try JSONDecoder().decode(Wire.self, from: data)
        } catch {
            throw AIError.invalidReply("The reply didn’t match the routine format.")
        }
        let name = wire.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100 else { throw AIError.invalidReply("The reply had no usable name.") }

        let command = wire.command?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let program = wire.program?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let action: RoutineDraft.Action
        switch (command, program) {
        case (let command?, nil): action = .command(command)
        case (nil, let program?):
            guard program.hasPrefix("/") || program.hasPrefix("~/") else { throw AIError.invalidReply("The program must be an absolute path.") }
            action = .file((program as NSString).expandingTildeInPath)
        default: throw AIError.invalidReply("The reply must give either a command or a program.")
        }

        func inRange(_ value: Int?, _ range: ClosedRange<Int>) -> Bool { value.map(range.contains) ?? true }
        var slots: [CalendarSlot] = []
        for slot in wire.schedule.calendar ?? [] {
            guard inRange(slot.minute, 0...59), inRange(slot.hour, 0...23), inRange(slot.day, 1...31),
                  inRange(slot.weekday, 0...7), inRange(slot.month, 1...12) else {
                throw AIError.invalidReply("The schedule has a value out of range.")
            }
            slots.append(CalendarSlot(minute: slot.minute, hour: slot.hour, day: slot.day, weekday: slot.weekday, month: slot.month))
        }
        let interval = wire.schedule.intervalSeconds
        if let interval, interval < 60 { throw AIError.invalidReply("The interval must be at least a minute.") }
        // The schedule preview multiplies the interval, so a huge value would overflow before Create.
        if let interval, interval > Self.maxIntervalSeconds { throw AIError.invalidReply("The interval must be 30 days or less.") }
        guard !slots.isEmpty || interval != nil else { throw AIError.invalidReply("The reply had no schedule.") }
        guard slots.isEmpty || interval == nil else { throw AIError.invalidReply("The reply gave both a calendar and an interval.") }

        // A label the model made up from a placeholder owner is replaced by Telltale’s own.
        let proposed = wire.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = proposed.isEmpty || proposed.hasPrefix("com.user.") || RoutineLabel.problem(with: proposed, taken: []) != nil
            ? RoutineLabel.suggested(for: name)
            : proposed

        return RoutineSuggestion(
            name: name, label: label, action: action,
            triggers: Triggers(calendar: slots, interval: interval, runAtLoad: wire.schedule.runAtLoad ?? false)
        )
    }
}

/// One line of the Clean Up summary.
nonisolated struct CleanupEntry: Equatable, Sendable {
    /// An opaque per-request id ("r1", "w1"): labels and paths stay on this Mac.
    let id: String
    /// Redacted, one line.
    let summary: String
    /// What a click on the suggestion selects.
    let selection: String
    let name: String
}

/// A Clean Up suggestion that points at an existing item.
nonisolated struct CleanupSuggestion: Identifiable, Equatable, Sendable {
    var id: String { entryID + title }
    let entryID: String
    let name: String
    let title: String
    let reason: String
    let selection: String

    private struct Wire: Decodable {
        struct Item: Decodable { var id: String; var title: String?; var reason: String? }
        var suggestions: [Item]
    }

    /// Keeps only suggestions about items that were in the list, at most 8.
    static func decode(_ text: String, entries: [CleanupEntry]) throws -> [CleanupSuggestion] {
        guard let data = AIOutput.jsonObject(in: text) else { throw AIError.invalidReply("The reply had no JSON in it.") }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else {
            throw AIError.invalidReply("The reply didn’t match the suggestion format.")
        }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return wire.suggestions.compactMap { item -> CleanupSuggestion? in
            guard let entry = byID[item.id] else { return nil }
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Take a look"
            return CleanupSuggestion(entryID: entry.id, name: entry.name, title: title,
                                     reason: item.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", selection: entry.selection)
        }
        .uniqued()
        .prefix(8)
        .map(\.self)
    }
}

nonisolated extension CleanupSuggestion: Hashable {}

// MARK: Requests

/// An Explain, Diagnose or Clean Up request, shown in the AI sheet.
nonisolated struct AIRequest: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case explain, diagnose, cleanUp }
    enum State: Equatable, Sendable {
        case running
        case text(String)
        case suggestions([CleanupSuggestion])
        case failed(String)
    }

    let id = UUID()
    let kind: Kind
    /// The routine's name, or nil for Clean Up.
    let subject: String?
    let provider: String
    var state: State = .running

    var title: String {
        switch kind {
        case .explain: "Explain “\(subject ?? "")”"
        case .diagnose: "Diagnose “\(subject ?? "")”"
        case .cleanUp: "Clean Up Suggestions"
        }
    }
}

// MARK: Errors

nonisolated enum AIError: LocalizedError, Equatable {
    case notEnabled
    case notFound(String)
    case timedOut(Int)
    case cancelled
    case failed(status: Int32, message: String)
    case emptyReply
    case invalidReply(String)

    var errorDescription: String? {
        switch self {
        case .notEnabled: "Turn on AI in Settings first."
        case .notFound(let name): "Telltale can’t find \(name) on this Mac. Check Settings > AI."
        case .timedOut(let seconds): "The command didn’t answer within \(seconds) seconds, so Telltale stopped it."
        case .cancelled: "Cancelled."
        case .failed(let status, let message):
            message.isEmpty ? "The command ended with exit code \(status)." : "The command ended with exit code \(status): \(message)"
        case .emptyReply: "The command finished without an answer."
        case .invalidReply(let reason): "The answer couldn’t be used. \(reason)"
        }
    }
}
