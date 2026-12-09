import Foundation

/// A routine the user is creating in the New Routine sheet, before it becomes a plist.
nonisolated struct RoutineDraft: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        /// A script, program or app chosen in the file importer.
        case file(String)
        /// A command line run through `/bin/zsh -lc`.
        case command(String)
    }

    var name: String
    var label: String
    var action: Action
    var triggers: Triggers

    /// What launchd runs. Apps open and launchd waits for them to quit; scripts that are not
    /// executable run through zsh, so a missing `chmod +x` does not end in exit code 126.
    func programArguments(isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> [String] {
        switch action {
        case .command(let command):
            return ["/bin/zsh", "-lc", command.trimmingCharacters(in: .whitespacesAndNewlines)]
        case .file(let path):
            if Self.isAppBundle(path) { return ["/usr/bin/open", "-W", path] }
            return isExecutable(path) ? [path] : ["/bin/zsh", "-l", path]
        }
    }

    static func isAppBundle(_ path: String) -> Bool {
        path.hasSuffix(".app") || path.hasSuffix(".app/")
    }

    func plistURL(in directory: URL) -> URL {
        directory.appending(path: "\(label).plist")
    }

    func logPaths(in logDirectory: URL) -> (output: String, errors: String) {
        (logDirectory.appending(path: "\(label).log").path, logDirectory.appending(path: "\(label).err.log").path)
    }

    /// The plist launchd reads. Paths are absolute: launchd does not expand `~`.
    func plist(logDirectory: URL, isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> [String: Any] {
        let logs = logPaths(in: logDirectory)
        var dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": programArguments(isExecutable: isExecutable),
            "StandardOutPath": logs.output,
            "StandardErrorPath": logs.errors,
        ]
        PlistStore.apply(triggers, to: &dict)
        return dict
    }

    /// Something launchd needs that the draft does not have yet, in words for the sheet.
    var actionProblem: String? {
        switch action {
        case .command(let command):
            return command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Enter a command to run." : nil
        case .file(let path):
            if path.isEmpty { return "Choose a script or an app." }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return "This file doesn’t exist." }
            if isDirectory.boolValue && !Self.isAppBundle(path) { return "Choose a script or an app, not a folder." }
            return nil
        }
    }
}

/// launchd labels: generated from the routine's name, editable, and checked before saving.
nonisolated enum RoutineLabel {
    /// "Back Up Photos!" gives "back-up-photos".
    static func slug(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var result = ""
        for scalar in folded.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else if !result.isEmpty, !result.hasSuffix("-") {
                result += "-"
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        return result
    }

    /// `com.<short user name>.<slug>`, the reverse-DNS form launchd's own agents use.
    static func suggested(for name: String, user: String = NSUserName()) -> String {
        let owner = slug(user).replacingOccurrences(of: "-", with: "")
        return "com.\(owner.isEmpty ? "user" : owner).\(slug(name))"
    }

    /// Why a label cannot be used, or nil when it can.
    static func problem(with label: String, taken: Set<String>) -> String? {
        if label.isEmpty { return "Enter a label." }
        if label.count > 200 { return "The label is too long." }
        let allowed = label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
        if !allowed { return "Use only letters, numbers, dots, hyphens and underscores." }
        if label.hasPrefix(".") || label.hasSuffix(".") || label.contains("..") || label.hasSuffix("-") {
            return "The label can’t start or end with a dot, or end with a hyphen."
        }
        if label.lowercased().hasPrefix("com.apple.") { return "Labels that start with “com.apple.” belong to macOS." }
        if taken.contains(where: { $0.caseInsensitiveCompare(label) == .orderedSame }) { return "A routine with this label already exists." }
        return nil
    }
}
