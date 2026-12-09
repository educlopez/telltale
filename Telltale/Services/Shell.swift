import Foundation

nonisolated struct ShellResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    var succeeded: Bool { status == 0 }
}

nonisolated enum Shell {
    /// Runs a command off the main actor and returns its output. Never goes through a shell,
    /// so arguments with spaces (iCloud paths) need no quoting.
    /// `environment` adds to (or replaces keys in) the app's own environment, such as `LC_ALL=C`
    /// so numbers print with a dot whatever the user's region.
    @concurrent
    static func run(_ executable: String, _ arguments: [String], timeout: Duration = .seconds(15), environment: [String: String] = [:]) async throws -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err

        try process.run()
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            if process.isRunning { process.terminate() }
        }
        defer { watchdog.cancel() }

        // Read before waiting so a full pipe buffer cannot block the child.
        let stdoutData = out.fileHandleForReading.readDataToEndOfFile()
        let stderrData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return ShellResult(
            status: process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self)
        )
    }
}
