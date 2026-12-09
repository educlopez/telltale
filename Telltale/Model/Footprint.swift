import Foundation

/// What a coding agent added to the Mac: MCP servers, skills, hooks, plugins and the like.
nonisolated enum FootprintKind: String, Codable, CaseIterable, Sendable {
    case mcpServer, hook, plugin, skill, subagent, command, rule, instructions

    var title: String {
        switch self {
        case .mcpServer: "MCP Servers"
        case .hook: "Hooks"
        case .plugin: "Plugins"
        case .skill: "Skills"
        case .subagent: "Subagents"
        case .command: "Commands"
        case .rule: "Rules"
        case .instructions: "Instructions"
        }
    }

    /// "MCP server", for one item.
    var singular: String {
        switch self {
        case .mcpServer: "MCP server"
        case .hook: "hook"
        case .plugin: "plugin"
        case .skill: "skill"
        case .subagent: "subagent"
        case .command: "command"
        case .rule: "rule"
        case .instructions: "instructions file"
        }
    }

    func count(_ n: Int) -> String {
        switch self {
        case .instructions: return n == 1 ? "1 instructions file" : "\(n) instructions files"
        default: return n == 1 ? "1 \(singular)" : "\(n) \(singular)s"
        }
    }

    var symbol: String {
        switch self {
        case .mcpServer: "server.rack"
        case .hook: "arrow.trianglehead.branch"
        case .plugin: "puzzlepiece.extension.fill"
        case .skill: "book.closed.fill"
        case .subagent: "person.2.fill"
        case .command: "slash.circle.fill"
        case .rule: "list.bullet.rectangle.fill"
        case .instructions: "doc.text.fill"
        }
    }
}

/// A label and a value, such as "Transport" and "stdio". Values are already redacted.
nonisolated struct FootprintFact: Hashable, Codable, Sendable {
    let label: String
    let value: String
}

nonisolated struct FootprintItem: Identifiable, Hashable, Sendable {
    /// Includes the defining file, so a hook on the same event in settings.json and settings.local.json,
    /// or CLAUDE.md and .claude/CLAUDE.md in one project, stay two items.
    var id: String { "\(tool)|\(kind.rawValue)|\(scope ?? "")|\(definedIn)|\(name)" }
    let tool: String
    let kind: FootprintKind
    let name: String
    /// One line: the command or URL, the description, the hook's command.
    var summary: String
    var facts: [FootprintFact] = []
    /// What Reveal in Finder opens: the defining file, or a plugin's install folder.
    var path: String
    /// The file whose contents declare the item. Stable across updates (a plugin's install folder
    /// changes with its version; the list that names it does not).
    let definedIn: String
    /// A project folder for project-level items; nil for the user's own.
    var scope: String?
    var modified: Date?
    var size: Int64?
    var isEnabled = true
    /// Everything that identifies its setup, without secret values, for the activity log.
    var fingerprint: String

    init(tool: String, kind: FootprintKind, name: String, summary: String, facts: [FootprintFact] = [], path: String,
         scope: String? = nil, modified: Date? = nil, size: Int64? = nil, isEnabled: Bool = true, fingerprint: String? = nil,
         definedIn: String? = nil) {
        self.tool = tool
        self.kind = kind
        self.name = name
        self.summary = summary
        self.facts = facts
        self.path = path
        self.definedIn = definedIn ?? path
        self.scope = scope
        self.modified = modified
        self.size = size
        self.isEnabled = isEnabled
        self.fingerprint = fingerprint ?? ([summary] + facts.map { "\($0.label)=\($0.value)" } + [isEnabled ? "on" : "off"]).joined(separator: "\n")
    }
}

/// One coding agent found on disk, and what it set up.
nonisolated struct AgentTool: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// Its folder in the home directory, such as ~/.claude.
    let home: String
    /// The app, when one is installed, for its icon.
    var appPath: String?
    var facts: [FootprintFact] = []
    var items: [FootprintItem] = []

    func items(_ kind: FootprintKind) -> [FootprintItem] { items.filter { $0.kind == kind } }

    /// "3 MCP servers · 12 skills"
    var summary: String {
        let parts = FootprintKind.allCases.compactMap { kind -> String? in
            let n = items(kind).count
            return n == 0 ? nil : kind.count(n)
        }
        return parts.isEmpty ? "Nothing set up" : parts.prefix(2).joined(separator: " · ")
    }

    static let order = ["claude-code", "codex", "cursor", "gemini", "opencode", "grok", "windsurf", "shared"]

    var symbol: String {
        switch id {
        case "claude-code": "asterisk"
        case "codex": "chevron.left.forwardslash.chevron.right"
        case "cursor": "cursorarrow.rays"
        case "gemini": "sparkle"
        case "opencode": "terminal.fill"
        case "grok": "bolt.fill"
        case "windsurf": "wind"
        case "shared": "shippingbox.fill"
        default: "cpu"
        }
    }

    var hue: RoutineGlyph.Hue {
        switch id {
        case "claude-code": .orange
        case "codex": .indigo
        case "cursor": .gray
        case "gemini": .blue
        case "opencode": .teal
        case "grok": .purple
        case "windsurf": .cyan
        case "shared": .brown
        default: .gray
        }
    }
}

// MARK: Parsers

nonisolated enum FootprintParser {
    /// MCP servers from the `mcpServers` object of `.claude.json`, `.mcp.json`, Cursor's `mcp.json`,
    /// Gemini's `settings.json`, or OpenCode's `mcp`. Env values and header values never leave this function.
    static func mcpServers(_ servers: [String: Any], tool: String, path: String, scope: String? = nil, modified: Date? = nil) -> [FootprintItem] {
        servers.keys.sorted().compactMap { name in
            guard let config = servers[name] as? [String: Any] else { return nil }
            return mcpServer(name: name, config: config, tool: tool, path: path, scope: scope, modified: modified)
        }
    }

    static func mcpServer(name: String, config: [String: Any], tool: String, path: String, scope: String?, modified: Date?) -> FootprintItem {
        // OpenCode puts the command and its arguments in one array.
        var command = config["command"] as? String
        var args = (config["args"] as? [Any])?.map { "\($0)" } ?? []
        if let array = config["command"] as? [Any], let first = array.first {
            command = "\(first)"
            args = array.dropFirst().map { "\($0)" } + args
        }
        let url = (config["url"] as? String) ?? (config["httpUrl"] as? String) ?? (config["serverUrl"] as? String)
        let declared = (config["type"] as? String) ?? (config["transport"] as? String)
        let transport = declared ?? (url != nil ? (url!.hasSuffix("/sse") ? "sse" : "http") : "stdio")
        let envKeys = ((config["env"] as? [String: Any]) ?? (config["environment"] as? [String: Any]))?.keys.sorted() ?? []
        let headerKeys = (config["headers"] as? [String: Any])?.keys.sorted() ?? []
        let disabled = (config["disabled"] as? Bool) == true || (config["enabled"] as? Bool) == false

        // Each argument is redacted on its own first, so a value with spaces never splits around the mask.
        let commandLine = command.map { (Redaction.redactArguments([$0] + args)).map(quoteIfNeeded).joined(separator: " ") }
        let shownURL = url.map(Redaction.redactURL)
        var facts = [FootprintFact(label: "Transport", value: transport)]
        if let commandLine { facts.append(FootprintFact(label: "Command", value: commandLine)) }
        if let shownURL { facts.append(FootprintFact(label: "URL", value: shownURL)) }
        if !envKeys.isEmpty { facts.append(FootprintFact(label: "Environment", value: envKeys.map { "\($0)=\(Redaction.mask)" }.joined(separator: ", "))) }
        if !headerKeys.isEmpty { facts.append(FootprintFact(label: "Headers", value: headerKeys.map { "\($0): \(Redaction.mask)" }.joined(separator: ", "))) }
        return FootprintItem(tool: tool, kind: .mcpServer, name: name, summary: shownURL ?? commandLine ?? transport, facts: facts,
                             path: path, scope: scope, modified: modified, isEnabled: !disabled)
    }

    private static func quoteIfNeeded(_ argument: String) -> String {
        argument.contains(" ") ? "\"\(argument)\"" : argument
    }

    /// Hooks in Claude Code's and Codex's shape (`{"hooks": {"Event": [{"matcher": …, "hooks": [{"command": …}]}]}}`)
    /// or Cursor's (`{"hooks": {"event": [{"command": …}]}}`).
    static func hooks(_ root: [String: Any], tool: String, path: String, scope: String? = nil, modified: Date? = nil) -> [FootprintItem] {
        guard let events = root["hooks"] as? [String: Any] else { return [] }
        var result: [FootprintItem] = []
        for event in events.keys.sorted() {
            guard let entries = events[event] as? [[String: Any]] else { continue }
            for (index, entry) in entries.enumerated() {
                let matcher = (entry["matcher"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let commands: [[String: Any]] = (entry["hooks"] as? [[String: Any]]) ?? [entry]
                for (inner, hook) in commands.enumerated() {
                    let command = (hook["command"] as? String) ?? (hook["prompt"] as? String) ?? (hook["type"] as? String) ?? "hook"
                    let shown = Redaction.redactCommand(command.trimmingCharacters(in: .whitespacesAndNewlines))
                    var facts = [FootprintFact(label: "Event", value: event)]
                    if let matcher { facts.append(FootprintFact(label: "Matcher", value: matcher)) }
                    facts.append(FootprintFact(label: "Command", value: shown))
                    // Event plus position keeps two hooks on one event apart.
                    let suffix = commands.count > 1 || entries.count > 1 ? " #\(index + 1)\(commands.count > 1 ? ".\(inner + 1)" : "")" : ""
                    let name = matcher.map { "\(event) (\($0))" } ?? event
                    result.append(FootprintItem(tool: tool, kind: .hook, name: name + suffix, summary: shown, facts: facts,
                                                path: path, scope: scope, modified: modified,
                                                fingerprint: "\(event)|\(matcher ?? "")|\(shown)"))
                }
            }
        }
        return result
    }

    /// Codex's `config.toml`: the model, MCP servers in `[mcp_servers.<name>]` and plugins in `[plugins."<name>"]`.
    static func codexConfig(_ text: String, path: String, modified: Date?, tool: String = "codex") -> (facts: [FootprintFact], items: [FootprintItem]) {
        let tables = TOMLParser.parse(text)
        var facts: [FootprintFact] = []
        if case .string(let model)? = tables[[]]?["model"] { facts.append(FootprintFact(label: "Model", value: model)) }
        var items: [FootprintItem] = []
        for (key, values) in tables.sorted(by: { $0.key.joined(separator: ".") < $1.key.joined(separator: ".") }) {
            if key.count == 2, key[0] == "mcp_servers" {
                var config: [String: Any] = [:]
                for (name, value) in values { config[name] = value.any }
                if let env = tables[key + ["env"]] { config["env"] = Dictionary(uniqueKeysWithValues: env.keys.map { ($0, "") }) }
                if let headers = tables[key + ["http_headers"]] ?? tables[key + ["headers"]] {
                    config["headers"] = Dictionary(uniqueKeysWithValues: headers.keys.map { ($0, "") })
                }
                if case .table(let inlineEnv)? = values["env"] { config["env"] = Dictionary(uniqueKeysWithValues: inlineEnv.keys.map { ($0, "") }) }
                items.append(mcpServer(name: key[1], config: config, tool: tool, path: path, scope: nil, modified: modified))
            } else if key.count == 2, key[0] == "plugins" {
                let enabled: Bool = if case .bool(let value)? = values["enabled"] { value } else { true }
                items.append(FootprintItem(tool: tool, kind: .plugin, name: key[1], summary: enabled ? "Enabled" : "Turned off",
                                           path: path, modified: modified, isEnabled: enabled))
            }
        }
        return (facts, items)
    }

    /// Plugins Claude Code installed (`~/.claude/plugins/installed_plugins.json`), with which are on.
    static func claudePlugins(_ installed: [String: Any], enabled: [String: Bool], path: String) -> [FootprintItem] {
        guard let plugins = installed["plugins"] as? [String: Any] else { return [] }
        return plugins.keys.sorted().compactMap { name in
            let entry = (plugins[name] as? [[String: Any]])?.first ?? (plugins[name] as? [String: Any])
            guard let entry else { return nil }
            let version = entry["version"] as? String
            let installPath = entry["installPath"] as? String
            let isOn = enabled[name] ?? false
            var facts: [FootprintFact] = []
            if let version { facts.append(FootprintFact(label: "Version", value: version)) }
            if let scope = entry["scope"] as? String { facts.append(FootprintFact(label: "Scope", value: scope)) }
            if let installed = entry["installedAt"] as? String { facts.append(FootprintFact(label: "Installed", value: String(installed.prefix(10)))) }
            let updated = (entry["lastUpdated"] as? String).flatMap(isoDate)
            let parts = [version.map { "Version \($0)" }, isOn ? "On" : "Off"].compactMap(\.self)
            return FootprintItem(tool: "claude-code", kind: .plugin, name: name, summary: parts.joined(separator: " · "), facts: facts,
                                 path: installPath ?? path, modified: updated, isEnabled: isOn,
                                 fingerprint: "\(version ?? "")|\(isOn)", definedIn: path)
        }
    }

    static func isoDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// `~/.agents/.skill-lock.json`, written by `npx skills`: where each shared skill came from.
    static func skillLock(_ root: [String: Any]) -> [String: [FootprintFact]] {
        guard let skills = root["skills"] as? [String: Any] else { return [:] }
        var result: [String: [FootprintFact]] = [:]
        for (name, value) in skills {
            guard let entry = value as? [String: Any] else { continue }
            var facts: [FootprintFact] = []
            if let source = entry["source"] as? String { facts.append(FootprintFact(label: "Source", value: source)) }
            if let version = entry["version"] as? String { facts.append(FootprintFact(label: "Version", value: version)) }
            if let hash = entry["skillFolderHash"] as? String { facts.append(FootprintFact(label: "Revision", value: String(hash.prefix(7)))) }
            if let updated = (entry["updatedAt"] as? String) ?? (entry["installedAt"] as? String) {
                facts.append(FootprintFact(label: "Updated", value: String(updated.prefix(10))))
            }
            result[name] = facts
        }
        return result
    }
}

// MARK: SKILL.md frontmatter

nonisolated enum Frontmatter {
    /// The YAML frontmatter between the first two `---` lines, flat keys only. Handles plain, quoted and
    /// block scalars (`>-`, `>`, `|`, `|-`). Nested keys are skipped.
    static func parse(_ text: String) -> [String: String] {
        var lines = text.components(separatedBy: .newlines)
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }
        lines.removeFirst()
        var result: [String: String] = [:]
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            index += 1
            guard !line.hasPrefix(" "), !line.hasPrefix("\t"), let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if let indicator = value.first, indicator == ">" || indicator == "|" {
                var block: [String] = []
                while index < lines.count, lines[index].hasPrefix(" ") || lines[index].hasPrefix("\t") || lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    if lines[index].trimmingCharacters(in: .whitespaces) == "---" { break }
                    block.append(lines[index].trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                while block.last?.isEmpty == true { block.removeLast() }
                value = indicator == ">" ? block.filter { !$0.isEmpty }.joined(separator: " ") : block.joined(separator: "\n")
            } else if value.count >= 2, let q = value.first, q == "\"" || q == "'", value.last == q {
                value = String(value.dropFirst().dropLast())
                if q == "\"" { value = value.replacingOccurrences(of: "\\\"", with: "\"") } else { value = value.replacingOccurrences(of: "''", with: "'") }
            }
            if !key.isEmpty, !value.isEmpty { result[key] = value }
        }
        return result
    }
}

// MARK: TOML

/// Just enough TOML to read agent configs: tables, dotted and quoted keys, strings, numbers, booleans,
/// arrays (also across lines) and inline tables. Arrays of tables (`[[x]]`) are skipped.
nonisolated enum TOMLValue: Equatable, Sendable {
    case string(String), number(Double), bool(Bool), array([TOMLValue]), table([String: TOMLValue])

    var any: Any {
        switch self {
        case .string(let s): s
        case .number(let n): n
        case .bool(let b): b
        case .array(let a): a.map(\.any)
        case .table(let t): t.mapValues(\.any)
        }
    }
}

nonisolated enum TOMLParser {
    static func parse(_ text: String) -> [[String]: [String: TOMLValue]] {
        var tables: [[String]: [String: TOMLValue]] = [[]: [:]]
        var current: [String]? = []
        let lines = text.components(separatedBy: .newlines)
        var index = 0
        while index < lines.count {
            var line = stripComment(lines[index]).trimmingCharacters(in: .whitespaces)
            index += 1
            if line.isEmpty { continue }
            if line.hasPrefix("[[") {
                current = nil
                continue
            }
            if line.hasPrefix("[") {
                let inner = line.dropFirst().split(separator: "]", maxSplits: 1).first.map(String.init) ?? ""
                let key = splitKey(inner)
                current = key
                if tables[key] == nil { tables[key] = [:] }
                continue
            }
            guard let table = current, let eq = equalsIndex(line) else { continue }
            // A value that continues on later lines: arrays and triple-quoted strings.
            while index < lines.count, needsMore(String(line[line.index(after: eq)...])) {
                line += "\n" + stripComment(lines[index])
                index += 1
            }
            var keyPath = splitKey(String(line[..<eq]))
            let raw = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let value = parseValue(raw), let last = keyPath.popLast() else { continue }
            let target = table + keyPath
            tables[target, default: [:]][last] = value
        }
        return tables
    }

    private static func equalsIndex(_ line: String) -> String.Index? {
        var quote: Character?
        for i in line.indices {
            let c = line[i]
            if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c } else if c == "=" { return i }
        }
        return nil
    }

    private static func needsMore(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"\"\"") || trimmed.hasPrefix("'''") {
            let quote = String(trimmed.prefix(3))
            return trimmed.dropFirst(3).range(of: quote) == nil
        }
        var depth = 0
        var q: Character?
        for c in trimmed {
            if let open = q { if c == open { q = nil } ; continue }
            if c == "\"" || c == "'" { q = c } else if c == "[" || c == "{" { depth += 1 } else if c == "]" || c == "}" { depth -= 1 }
        }
        return depth > 0
    }

    static func stripComment(_ line: String) -> String {
        var quote: Character?
        for i in line.indices {
            let c = line[i]
            if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c } else if c == "#" { return String(line[..<i]) }
        }
        return line
    }

    static func splitKey(_ text: String) -> [String] {
        var parts: [String] = []
        var buffer = ""
        var quote: Character?
        for c in text {
            if let q = quote {
                if c == q { quote = nil } else { buffer.append(c) }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "." {
                parts.append(buffer.trimmingCharacters(in: .whitespaces))
                buffer = ""
            } else {
                buffer.append(c)
            }
        }
        parts.append(buffer.trimmingCharacters(in: .whitespaces))
        return parts.filter { !$0.isEmpty }
    }

    static func parseValue(_ raw: String) -> TOMLValue? {
        var scanner = Substring(raw)
        let value = parseValue(&scanner)
        return value
    }

    private static func skipSpace(_ s: inout Substring) {
        while let c = s.first, c == " " || c == "\t" || c == "\n" || c == "\r" { s.removeFirst() }
    }

    private static func parseValue(_ s: inout Substring) -> TOMLValue? {
        skipSpace(&s)
        guard let c = s.first else { return nil }
        if s.hasPrefix("\"\"\"") || s.hasPrefix("'''") {
            let quote = String(s.prefix(3))
            s.removeFirst(3)
            guard let end = s.range(of: quote) else { return .string(String(s)) }
            let body = String(s[..<end.lowerBound])
            s = s[end.upperBound...]
            return .string(body.hasPrefix("\n") ? String(body.dropFirst()) : body)
        }
        if c == "\"" || c == "'" {
            s.removeFirst()
            var out = ""
            while let ch = s.first {
                s.removeFirst()
                if ch == c { break }
                if ch == "\\" && c == "\"", let next = s.first {
                    s.removeFirst()
                    switch next {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    default: out.append(next)
                    }
                } else {
                    out.append(ch)
                }
            }
            return .string(out)
        }
        if c == "[" {
            s.removeFirst()
            var items: [TOMLValue] = []
            while true {
                skipSpace(&s)
                guard let next = s.first else { break }
                if next == "]" { s.removeFirst(); break }
                if next == "," { s.removeFirst(); continue }
                if next == "#" { while let x = s.first, x != "\n" { s.removeFirst() }; continue }
                guard let item = parseValue(&s) else { break }
                items.append(item)
            }
            return .array(items)
        }
        if c == "{" {
            s.removeFirst()
            var table: [String: TOMLValue] = [:]
            while true {
                skipSpace(&s)
                guard let next = s.first else { break }
                if next == "}" { s.removeFirst(); break }
                if next == "," { s.removeFirst(); continue }
                guard let eq = s.firstIndex(of: "=") else { break }
                let key = splitKey(String(s[..<eq])).joined(separator: ".")
                s = s[s.index(after: eq)...]
                guard let value = parseValue(&s) else { break }
                table[key] = value
            }
            return .table(table)
        }
        var token = ""
        while let ch = s.first, ch != ",", ch != "]", ch != "}", ch != "\n" { token.append(ch); s.removeFirst() }
        token = token.trimmingCharacters(in: .whitespaces)
        if token == "true" { return .bool(true) }
        if token == "false" { return .bool(false) }
        if let number = Double(token.replacingOccurrences(of: "_", with: "")) { return .number(number) }
        return token.isEmpty ? nil : .string(token)
    }
}
