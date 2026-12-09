import Foundation
import Synchronization

/// The outcome of one run: exit status, and what it wrote.
nonisolated struct CLIRun: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    /// What the CLI wrote to its output file, when it was given one.
    let outputFile: String
}

/// Runs a CLI with files for stdin, stdout and stderr instead of pipes, so a full pipe or a child that
/// keeps a pipe open can never hang Telltale. Times out, and stops the process when the task is cancelled.
nonisolated enum CLIProcess {
    /// - Parameters:
    ///   - arguments: given the empty working folder and the output file path.
    ///   - input: written to a file the process reads as stdin. Never put on the command line.
    @concurrent
    static func run(
        executable: String,
        input: String = "",
        timeout: Duration,
        environment: [String: String]? = nil,
        arguments: @Sendable (_ workingDirectory: String, _ outputFile: String) -> [String]
    ) async throws -> CLIRun {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        let base = fileManager.temporaryDirectory.appending(path: "telltale-ai-\(UUID().uuidString)")
        let work = base.appending(path: "work")
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: base.path)
        defer { try? fileManager.removeItem(at: base) }

        let inputURL = base.appending(path: "stdin")
        let stdoutURL = base.appending(path: "stdout")
        let stderrURL = base.appending(path: "stderr")
        let outputURL = base.appending(path: "last-message.txt")
        for (url, contents) in [(inputURL, Data(input.utf8)), (stdoutURL, Data()), (stderrURL, Data())] {
            guard fileManager.createFile(atPath: url.path, contents: contents, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let stdinHandle = try FileHandle(forReadingFrom: inputURL)
        let stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
        let stderrHandle = try FileHandle(forWritingTo: stderrURL)
        defer {
            try? stdinHandle.close()
            try? stdoutHandle.close()
            try? stderrHandle.close()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments(work.path, outputURL.path)
        process.currentDirectoryURL = work
        if let environment { process.environment = environment }
        process.standardInput = stdinHandle
        process.standardOutput = stdoutHandle
        process.standardError = stderrHandle

        let control = ProcessControl(process)
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, any Error>) in
                process.terminationHandler = { finished in continuation.resume(returning: finished.terminationStatus) }
                do {
                    try control.launch()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                    return
                }
                control.startWatchdog(after: timeout)
            }
        } onCancel: {
            control.stop(.cancelled)
        }
        control.cancelWatchdog()

        switch control.stopReason {
        case .cancelled: throw AIError.cancelled
        case .timedOut: throw AIError.timedOut(Int(timeout.components.seconds))
        case nil: break
        }
        let read = { (url: URL) in (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        return CLIRun(status: status, stdout: read(stdoutURL), stderr: read(stderrURL), outputFile: read(outputURL))
    }
}

/// Launch, stop and timeout for one process, safe to call from the cancellation handler and the watchdog.
private nonisolated final class ProcessControl: Sendable {
    enum StopReason: Sendable { case cancelled, timedOut }

    private struct State {
        var launched = false
        var reason: StopReason?
        var watchdog: Task<Void, Never>?
    }

    // Every use of the process goes through the lock.
    private let process: Process
    private let state = Mutex(State())

    init(_ process: Process) { self.process = process }

    var stopReason: StopReason? { state.withLock { $0.reason } }

    /// Refuses to start when a stop came first.
    func launch() throws {
        try state.withLock { state in
            if state.reason != nil { throw AIError.cancelled }
            try process.run()
            state.launched = true
        }
    }

    func startWatchdog(after timeout: Duration) {
        let task = Task.detached { [self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            stop(.timedOut)
        }
        state.withLock { $0.watchdog = task }
    }

    func cancelWatchdog() {
        state.withLock { $0.watchdog?.cancel() }
    }

    /// SIGTERM, then SIGKILL after 3 seconds if it is still there.
    func stop(_ reason: StopReason) {
        let pid: Int32? = state.withLock { state in
            guard state.reason == nil else { return nil }
            state.reason = reason
            guard state.launched, process.isRunning else { return nil }
            process.terminate()
            return process.processIdentifier
        }
        guard let pid else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [self] in
            let stillRunning = state.withLock { _ in process.isRunning && process.processIdentifier == pid }
            if stillRunning { kill(pid, SIGKILL) }
        }
    }
}

/// Finds and runs the coding-agent CLIs.
nonisolated enum AIRunner {
    static let defaultTimeout: Duration = .seconds(90)

    /// Sends a prompt to a CLI on stdin, in an empty folder, and returns its answer.
    /// Non-zero exit codes throw with the end of stderr.
    @concurrent
    static func ask(_ cli: DetectedCLI, prompt: String, timeout: Duration = defaultTimeout) async throws -> String {
        let provider = cli.provider, flags = cli.flags
        return try await ask(executable: cli.path, prompt: prompt, timeout: timeout) { work, output in
            AICommandLine.arguments(for: provider, flags: flags, workingDirectory: work, outputFile: output)
        }
    }

    /// The same, with any argument list: the tests run fake CLIs through it.
    @concurrent
    static func ask(executable: String, prompt: String, timeout: Duration = defaultTimeout,
                    arguments: @escaping @Sendable (String, String) -> [String]) async throws -> String {
        let run = try await CLIProcess.run(executable: executable, input: prompt, timeout: timeout,
                                           environment: environment(for: executable), arguments: arguments)
        guard run.status == 0 else { throw AIError.failed(status: run.status, message: errorSummary(run)) }
        let answer = (run.outputFile.isEmpty ? run.stdout : run.outputFile).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else {
            let summary = errorSummary(run)
            throw summary.isEmpty ? AIError.emptyReply : AIError.failed(status: run.status, message: summary)
        }
        return LogReader.stripANSI(answer)
    }

    /// The last lines of stderr (or stdout when stderr is empty), redacted, for an error message.
    static func errorSummary(_ run: CLIRun) -> String {
        let source = run.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? run.stdout : run.stderr
        let lines = LogReader.stripANSI(source).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Some CLIs (codex) echo the prompt to stderr before the error: prefer their explicit error lines.
        let errors = lines.filter { $0.uppercased().hasPrefix("ERROR") }
        return Redaction.redactCommand((errors.isEmpty ? Array(lines.suffix(4)) : Array(errors.suffix(2))).joined(separator: " "))
    }

    /// The app's environment, with the CLI's own folder and the usual install folders on PATH
    /// (a Node-based CLI needs `node` next to it), and no colour codes.
    static func environment(for executable: String) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let existing = (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        let folder = (executable as NSString).deletingLastPathComponent
        environment["PATH"] = ([folder] + AICommandLine.searchDirectories(home: home) + existing).uniqued().joined(separator: ":")
        environment["NO_COLOR"] = "1"
        environment["TERM"] = "dumb"
        // Started from inside a Claude Code session (a terminal launch), Claude Code would see itself nested.
        environment["CLAUDECODE"] = nil
        return environment
    }

    // MARK: Detection

    /// Looks for every supported CLI: the usual folders first, then the user's login shell.
    @concurrent
    static func detectAll() async -> [DetectedCLI] {
        await withTaskGroup(of: DetectedCLI?.self) { group in
            for provider in AIProvider.allCases { group.addTask { await detect(provider) } }
            var found: [DetectedCLI] = []
            for await cli in group { if let cli { found.append(cli) } }
            return found.sorted { AIProvider.allCases.firstIndex(of: $0.provider)! < AIProvider.allCases.firstIndex(of: $1.provider)! }
        }
    }

    @concurrent
    static func detect(_ provider: AIProvider) async -> DetectedCLI? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var path = AICommandLine.find(provider.executable, in: AICommandLine.searchDirectories(home: home))
        if path == nil { path = await loginShellLookup(provider.executable) }
        guard let path else { return nil }
        let environment = environment(for: path)
        async let version = try? CLIProcess.run(executable: path, timeout: .seconds(10), environment: environment) { _, _ in ["--version"] }
        async let help = try? CLIProcess.run(executable: path, timeout: .seconds(10), environment: environment) { _, _ in provider.helpArguments }
        let (versionRun, helpRun) = await (version, help)
        guard let versionRun, versionRun.status == 0 else { return nil }
        return DetectedCLI(
            provider: provider, path: path,
            version: AICommandLine.version(from: versionRun.stdout + versionRun.stderr),
            flags: helpRun.map { AICommandLine.flags(inHelp: $0.stdout + $0.stderr) } ?? []
        )
    }

    /// `command -v` in the user's login shell, then in an interactive one (where nvm and most PATH lines
    /// live), each with a timeout. `name` is one of Telltale's own fixed executable names, never user input.
    @concurrent
    static func loginShellLookup(_ name: String) async -> String? {
        for flags in ["-lc", "-ilc"] {
            guard let run = try? await CLIProcess.run(executable: "/bin/zsh", timeout: .seconds(6), arguments: { _, _ in [flags, "command -v \(name)"] }),
                  run.status == 0 else { continue }
            let path = run.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { $0.hasPrefix("/") }
            if let path, FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
}

/// Reads what Explain and Diagnose send, off the main actor, already redacted.
nonisolated enum AIContextReader {
    /// The plist on disk as redacted XML text, or a note when it can't be read.
    @concurrent
    static func plistText(at url: URL) async -> String {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return "(The plist couldn’t be read.)"
        }
        return AIPrompt.plistText(plist, home: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// The last lines of the routine's logs, at most `AIPrompt.logLines` in all: with two logs,
    /// the error log gets two thirds of them.
    @concurrent
    static func logTails(stdout: String?, stderr: String?) async -> [(name: String, lines: [String])] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let total = AIPrompt.logLines
        let separate = stdout != nil && stderr != nil && stdout != stderr
        var sources: [(path: String, name: String, count: Int)] = []
        if let stderr { sources.append((stderr, separate ? "the error log" : "the log", separate ? total * 2 / 3 : total)) }
        if let stdout, stdout != stderr { sources.append((stdout, separate ? "the output log" : "the log", separate ? total / 3 : total)) }
        var result: [(name: String, lines: [String])] = []
        for source in sources {
            let snapshot = await LogReader.tail(source.path, maxBytes: 32 * 1024)
            guard snapshot.exists else { continue }
            result.append((source.name, AIPrompt.tail(snapshot.text, count: source.count, home: home)))
        }
        return result
    }
}
