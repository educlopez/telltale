import Foundation

/// A line in a shell startup file that a tool or an installer usually adds.
nonisolated struct ShellLine: Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case path, initializer, source, alias, export

        var title: String {
            switch self {
            case .path: "PATH"
            case .initializer: "Init"
            case .source: "Source"
            case .alias: "Alias"
            case .export: "Variable"
            }
        }

        var symbol: String {
            switch self {
            case .path: "point.topleft.down.to.point.bottomright.curvepath"
            case .initializer: "bolt.horizontal.fill"
            case .source: "arrow.down.doc.fill"
            case .alias: "character.cursor.ibeam"
            case .export: "equal.square.fill"
            }
        }
    }

    var id: String { "\(number)" }
    let number: Int
    let kind: Kind
    /// Already redacted.
    let text: String
    /// "bun", "nvm", "Claude Code"… when the line says so.
    let tool: String?
}

nonisolated struct ShellFile: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    /// The file that sources this one, for files read one level down.
    var sourcedBy: String?
    var modified: Date?
    var lineCount: Int
    var lines: [ShellLine]
    /// A hash of the whole file, to notice edits to lines that are not shown.
    var contentHash: String

    var name: String { (path as NSString).abbreviatingWithTildeInPath }
}

nonisolated enum ShellStartup {
    /// Files a login or interactive shell reads, in the home folder.
    static let fileNames = [".zshenv", ".zprofile", ".zshrc", ".zlogin", ".bash_profile", ".bashrc", ".profile"]

    /// Classifies one line; nil for blank lines, comments, and lines that are not a tool's footprint.
    static func classify(_ raw: String, number: Int, redactAllValues: Bool = false) -> ShellLine? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        let kind: ShellLine.Kind
        if line.range(of: #"(^|\s|;)(export\s+)?(PATH|path|MANPATH|FPATH|fpath)\+?="#, options: .regularExpression) != nil
            || line.range(of: #"^(typeset|path)\s.*path"#, options: .regularExpression) != nil
            || line.hasPrefix("fpath=") || line.hasPrefix("fpath+=") || line.hasPrefix("path+=") || line.hasPrefix("path=(") {
            kind = .path
        } else if line.range(of: #"eval\s+["']?\$\("#, options: .regularExpression) != nil || line.range(of: #"^eval\s"#, options: .regularExpression) != nil {
            kind = .initializer
        } else if line.range(of: #"^(\[[^\]]*\]\s*&&\s*|\[\[[^\]]*\]\]\s*&&\s*|if\s.*then\s+)?\\?(source|\.)\s+\S"#, options: .regularExpression) != nil {
            kind = .source
        } else if line.hasPrefix("alias ") {
            kind = .alias
        } else if line.range(of: #"^export\s+[A-Za-z_][A-Za-z0-9_]*="#, options: .regularExpression) != nil {
            kind = .export
        } else {
            return nil
        }
        let text = redactAllValues ? Redaction.redactCommand(redactAll(line)) : Redaction.redactCommand(line)
        return ShellLine(number: number, kind: kind, text: text, tool: attribute(line))
    }

    /// In a file that holds secrets (its name says so), every assigned value is hidden.
    static func redactAll(_ line: String) -> String {
        // The whole value, quoted strings with spaces and escaped quotes included.
        guard let regex = try? NSRegularExpression(pattern: #"([A-Za-z_][A-Za-z0-9_]*)="# + Redaction.valuePattern) else { return line }
        let ns = line as NSString
        return regex.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "$1=\(Redaction.mask)")
    }

    static func isSecretFile(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return ["secret", "token", "credential", ".env", "keys", "private"].contains { name.contains($0) }
    }

    /// Which tool added a line, when it says so.
    static func attribute(_ line: String) -> String? {
        let lower = line.lowercased()
        let rules: [(String, String)] = [
            ("claude", "Claude Code"), ("anthropic", "Claude Code"), ("codex", "Codex"), ("openai", "Codex"),
            ("cursor", "Cursor"), ("gemini", "Gemini CLI"), ("grok", "Grok"), ("opencode", "OpenCode"),
            ("windsurf", "Windsurf"), ("codeium", "Windsurf"), ("kiro", "Kiro"), ("antigravity", "Antigravity"),
            ("rtk", "rtk"), ("bun", "bun"), ("nvm", "nvm"), ("pnpm", "pnpm"), ("mise", "mise"), ("conda", "conda"),
            ("miniforge", "conda"), ("homebrew", "Homebrew"), ("brew", "Homebrew"), ("cargo", "Rust"), ("rustup", "Rust"),
            ("pyenv", "pyenv"), ("rbenv", "rbenv"), ("volta", "Volta"), ("fnm", "fnm"), ("zoxide", "zoxide"),
            ("starship", "Starship"), ("fzf", "fzf"), ("deno", "Deno"), ("sdkman", "SDKMAN"), ("orbstack", "OrbStack"),
            ("docker", "Docker"), ("google-cloud-sdk", "Google Cloud SDK"), ("lmstudio", "LM Studio"), ("ollama", "Ollama"),
            ("console-ninja", "Console Ninja"), ("herd", "Herd"), ("composer", "Composer"), ("flutter", "Flutter"),
            ("android", "Android SDK"), ("go/bin", "Go"), ("gopath", "Go"), ("uv ", "uv"), ("pipx", "pipx"), ("direnv", "direnv"),
            ("atuin", "Atuin"), ("asdf", "asdf"), ("java_home", "Java"), ("postgres", "Postgres"), ("lazygit", "lazygit"),
            ("eza", "eza"), ("bat ", "bat"), ("vercel", "Vercel"), ("supabase", "Supabase"), ("warp", "Warp"),
        ]
        for (needle, tool) in rules {
            guard let range = lower.range(of: needle) else { continue }
            // Whole words only: "bun" in "bundle" is not bun.
            let before = range.lowerBound == lower.startIndex ? nil : lower[lower.index(before: range.lowerBound)]
            let after = range.upperBound == lower.endIndex ? nil : lower[range.upperBound]
            let isEdge: (Character?) -> Bool = { $0 == nil || !($0!.isLetter) }
            if isEdge(before) && (isEdge(after) || needle.hasSuffix(" ") || needle.contains("/")) { return tool }
        }
        return nil
    }

    /// Files a line sources, resolved against the home folder. Lines that build the path from other
    /// variables are skipped, because the shell would need to run to know them.
    static func sourcedPath(_ line: String, home: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|&&\s*|then\s+|;\s*)\\?(?:source|\.)\s+("[^"]+"|'[^']+'|\S+)"#) else { return nil }
        let ns = line as NSString
        guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var path = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        path = path.replacingOccurrences(of: "${HOME}", with: home).replacingOccurrences(of: "$HOME", with: home)
        if path.hasPrefix("~/") { path = home + path.dropFirst(1) }
        guard path.hasPrefix("/"), !path.contains("$"), !path.contains("*"), !path.contains("`") else { return nil }
        return path
    }

    /// Reads one file's text into the lines worth showing.
    static func file(path: String, text: String, modified: Date?, sourcedBy: String? = nil) -> ShellFile {
        let rawLines = text.components(separatedBy: .newlines)
        let secret = isSecretFile(path)
        let lines = rawLines.enumerated().compactMap { classify($1, number: $0 + 1, redactAllValues: secret) }
        return ShellFile(path: path, sourcedBy: sourcedBy, modified: modified, lineCount: rawLines.count, lines: lines,
                         contentHash: StableHash.hex(text))
    }
}

/// A short, stable hash (FNV-1a, 64 bit) for fingerprints. Not for security.
nonisolated enum StableHash {
    static func hex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
