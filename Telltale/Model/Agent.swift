import Foundation

/// Who installed an agent, guessed from what it runs.
nonisolated enum AgentOrigin: String, Sendable, CaseIterable {
    case script
    case app
    case homebrew

    var title: String {
        switch self {
        case .script: "My Routines"
        case .app: "Apps"
        case .homebrew: "Homebrew"
        }
    }
}

/// A launchd agent as described by its plist on disk.
nonisolated struct AgentDefinition: Identifiable, Equatable, Sendable {
    var id: String { label }
    let label: String
    let plistURL: URL
    let program: String
    let arguments: [String]
    let triggers: Triggers
    let stdoutPath: String?
    let stderrPath: String?
    let disabledInPlist: Bool

    init(label: String, plistURL: URL, program: String, arguments: [String], triggers: Triggers,
         stdoutPath: String? = nil, stderrPath: String? = nil, disabledInPlist: Bool = false) {
        self.label = label
        self.plistURL = plistURL
        self.program = program
        self.arguments = arguments
        self.triggers = triggers
        self.stdoutPath = stdoutPath
        self.stderrPath = stderrPath
        self.disabledInPlist = disabledInPlist
    }

    init?(plist: [String: Any], url: URL) {
        guard let label = plist["Label"] as? String else { return nil }
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = plist["Program"] as? String ?? arguments.first ?? ""
        self.init(
            label: label,
            plistURL: url,
            program: program,
            arguments: arguments,
            triggers: Triggers(plist: plist),
            stdoutPath: plist["StandardOutPath"] as? String,
            stderrPath: plist["StandardErrorPath"] as? String,
            disabledInPlist: plist["Disabled"] as? Bool ?? false
        )
    }

    /// The file that does the real work: the script passed to a shell, or the program itself.
    var target: String {
        let shells = ["/bin/bash", "/bin/zsh", "/bin/sh", "/usr/bin/env", "/usr/bin/open"]
        guard shells.contains(program) else { return program }
        let rest = arguments.dropFirst().filter { !$0.hasPrefix("-") }
        // A whole argument that is a file wins, so a path with spaces stays in one piece;
        // otherwise it is a `-c` command line and the first word is what runs.
        return rest.last.map { argument in
            FileManager.default.fileExists(atPath: argument) ? argument : argument.split(separator: " ").first.map(String.init) ?? argument
        } ?? program
    }

    var targetName: String { (target as NSString).lastPathComponent }

    var origin: AgentOrigin {
        let paths = [program, target]
        if paths.contains(where: { $0.contains(".app/") }) { return .app }
        if paths.contains(where: { $0.hasPrefix("/opt/homebrew") || $0.hasPrefix("/usr/local/opt") }) || label.hasPrefix("homebrew.") { return .homebrew }
        return .script
    }

    /// Paths launchd needs that are not on disk. A missing program makes launchd exit with 78.
    var missingPaths: [String] {
        [program, target].uniqued().filter { $0.hasPrefix("/") && !FileManager.default.fileExists(atPath: $0) }
    }

    var logPaths: [String] { [stdoutPath, stderrPath].compactMap(\.self).uniqued() }

    /// Readable name: the app that owns it ("Setapp · Agent"), or the last part of the label ("Download invoices").
    var displayName: String {
        let last = label.split(separator: ".").last.map(String.init) ?? label
        let readable = last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalizedFirst
        guard let app = [program, target].lazy.compactMap(Self.appName).first else { return readable }
        // One app can install several agents (Setapp has four): keep the part that tells them apart.
        let rest = (readable.hasPrefix(app) ? String(readable.dropFirst(app.count)) : readable)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return rest.isEmpty ? app : "\(app) · \(rest.capitalizedFirst)"
    }

    /// The outermost ".app" in a path: "/Applications/Setapp.app/Contents/…/Agent.app/…" gives "Setapp".
    static func appName(in path: String) -> String? {
        guard let component = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) else { return nil }
        return String(component.dropLast(4))
    }
}

nonisolated extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
