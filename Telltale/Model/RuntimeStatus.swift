import Foundation

/// What launchd reports about a loaded job (`launchctl print gui/<uid>/<label>`).
nonisolated struct RuntimeStatus: Equatable, Sendable {
    var isLoaded = false
    var state: String?
    var pid: Int?
    var runs: Int?
    var lastExitCode: Int?
    /// A job killed by a signal reports "last terminating signal" instead of an exit code.
    var lastSignal: String?
    var jobState: String?

    var isRunning: Bool { pid != nil || state == "running" }

    static let notLoaded = RuntimeStatus()

    /// Parses only the top-level keys; nested blocks (event triggers, endpoints) repeat names like `state`.
    static func parse(_ output: String) -> RuntimeStatus {
        var status = RuntimeStatus(isLoaded: true)
        var depth = 0
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            defer {
                depth += rawLine.filter { $0 == "{" }.count
                depth -= rawLine.filter { $0 == "}" }.count
            }
            guard depth == 1, let range = line.range(of: " = ") else { continue }
            let key = String(line[..<range.lowerBound])
            let value = String(line[range.upperBound...])
            switch key {
            case "state": status.state = value
            case "pid": status.pid = Int(value)
            case "runs": status.runs = Int(value)
            case "last exit code":
                // "0", "78: EX_CONFIG" or "(never exited)"
                status.lastExitCode = Int(value.split(separator: ":").first ?? "")
            case "last terminating signal": status.lastSignal = value
            case "job state": status.jobState = value
            default: break
            }
        }
        return status
    }
}

/// Plain-language meaning of the exit codes these jobs actually return.
nonisolated enum ExitCodeExplanation {
    static func explain(_ code: Int) -> String {
        switch code {
        case 0: "Finished successfully."
        case 1: "The script failed. Check the error log."
        case 2: "A command was misused, or the script has a syntax error."
        case 78: "launchd cannot start the program (EX_CONFIG). Usually a path that no longer exists."
        case 64: "Wrong arguments (EX_USAGE)."
        case 65: "Bad input data (EX_DATAERR)."
        case 66: "An input file is missing (EX_NOINPUT)."
        case 69: "A service it needs is unavailable (EX_UNAVAILABLE)."
        case 70: "Internal software error (EX_SOFTWARE)."
        case 71: "Operating system error (EX_OSERR)."
        case 73: "Cannot create an output file (EX_CANTCREAT)."
        case 74: "Input/output error (EX_IOERR)."
        case 75: "Temporary failure; it will retry (EX_TEMPFAIL)."
        case 77: "Permission denied (EX_NOPERM)."
        case 126: "The script exists but is not executable."
        case 127: "Command not found. Something may be missing from launchd's PATH."
        case 128...159: "Killed by signal \(code - 128)\(signalName(code - 128))."
        default: "Exited with code \(code)."
        }
    }

    static func signalName(_ signal: Int) -> String {
        switch signal {
        case 2: " (SIGINT)"
        case 6: " (SIGABRT)"
        case 9: " (SIGKILL: likely a timeout or out of memory)"
        case 15: " (SIGTERM)"
        default: ""
        }
    }
}
