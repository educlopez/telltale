import Foundation

// MARK: Who started it

/// The first recognizable ancestor of a process: an agent CLI, a terminal app or a launchd routine.
nonisolated enum Starter: Hashable, Sendable {
    case claudeCode, codex, cursor, gemini, grok
    case terminal(String)
    case routine(String)
    case unknown

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Grok Build"
        case .gemini: "Gemini CLI"
        case .grok: "Grok Build CLI"
        case .terminal(let app): app
        case .routine(let name): name
        case .unknown: "Unknown"
        }
    }

    var symbol: String {
        switch self {
        case .claudeCode: "sparkle"
        case .codex: "curlybraces"
        case .cursor: "cursorarrow.rays"
        case .gemini: "sparkles"
        case .grok: "bolt.fill"
        case .terminal: "apple.terminal"
        case .routine: "clock.arrow.circlepath"
        case .unknown: "questionmark.circle"
        }
    }

    var isAgent: Bool {
        switch self {
        case .claudeCode, .codex, .cursor, .gemini, .grok: true
        default: false
        }
    }

    var isTerminal: Bool { if case .terminal = self { true } else { false } }

    /// Recognizes a process as an agent CLI or a terminal app. Routines are matched by pid, not here.
    static func recognize(_ record: ProcessRecord) -> Starter? {
        let name = record.name.lowercased()
        let exe = record.executable.lowercased()
        let args = record.args.lowercased()
        if name == "claude" || args.contains("@anthropic-ai/claude-code") || exe.contains("/.local/share/claude/") { return .claudeCode }
        if name == "codex" || args.contains("@openai/codex") { return .codex }
        if name == "cursor-agent" || exe.contains("/cursor.app/") || exe.contains("/grok build.app/") || args.contains("/cursor-agent") { return .cursor }
        if name == "gemini" || args.contains("@google/gemini-cli") { return .gemini }
        if name == "grok" || args.contains("grok-cli") { return .grok }
        if exe.contains("/terminal.app/") { return .terminal("Terminal") }
        if exe.contains("/iterm.app/") || exe.contains("/iterm2.app/") { return .terminal("iTerm2") }
        if exe.contains("/ghostty.app/") || name == "ghostty" { return .terminal("Ghostty") }
        if exe.contains("/warp.app/") || name == "stable" && exe.contains("warp") { return .terminal("Warp") }
        if exe.contains("/wezterm.app/") || name.hasPrefix("wezterm") { return .terminal("WezTerm") }
        if exe.contains("/rex.app/") || exe.contains("com.superlogical.rex") || name == "rex" { return .terminal("Rex") }
        return nil
    }

    /// Walks up from `pid`: the process itself counts only when it is a routine, so a routine's own
    /// server says “started by” that routine, while a shell's child says the terminal or agent above it.
    static func attribute(_ pid: Int32, in tree: ProcessTree, routines: [Int32: String]) -> Starter {
        if let label = routines[pid] { return .routine(label) }
        for ancestor in tree.ancestors(of: pid) {
            if let label = routines[ancestor.pid] { return .routine(label) }
            if let starter = recognize(ancestor) { return starter }
        }
        return .unknown
    }
}

// MARK: Kinds

nonisolated enum ServerKind: String, Sendable, CaseIterable {
    case vite, next, node, pythonHTTP, python, rails, ruby, php, postgres, redis, docker, other

    var title: String {
        switch self {
        case .vite: "Vite Dev Server"
        case .next: "Next.js Dev Server"
        case .node: "Node Server"
        case .pythonHTTP: "Python http.server"
        case .python: "Python Server"
        case .rails: "Rails Server"
        case .ruby: "Ruby Server"
        case .php: "PHP Server"
        case .postgres: "PostgreSQL"
        case .redis: "Redis"
        case .docker: "Docker"
        case .other: "Server"
        }
    }

    var symbol: String {
        switch self {
        case .vite: "bolt.fill"
        case .next: "triangle.fill"
        case .node: "hexagon.fill"
        case .pythonHTTP, .python: "chevron.left.forwardslash.chevron.right"
        case .rails, .ruby: "diamond.fill"
        case .php: "curlybraces"
        case .postgres: "cylinder.split.1x2.fill"
        case .redis: "square.stack.3d.up.fill"
        case .docker: "shippingbox.fill"
        case .other: "network"
        }
    }

    static func classify(_ record: ProcessRecord) -> ServerKind {
        let name = record.name.lowercased()
        let args = record.args.lowercased()
        let words = Set(args.split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init))
        if name.hasPrefix("com.docker") || name == "docker" || name == "vpnkit" || name.hasPrefix("docker-") { return .docker }
        if name == "postgres" || name == "postmaster" { return .postgres }
        if name.hasPrefix("redis-server") || name == "redis" { return .redis }
        if name == "node" || name == "bun" || name == "deno" || name.hasPrefix("node-") {
            if words.contains("vite") || words.contains("vite.js") { return .vite }
            if words.contains("next") || words.contains("next-server") || args.contains("next-server") || args.contains("next-router-worker") { return .next }
            return .node
        }
        if name == "vite" { return .vite }
        if name == "next-server" || name == "next" { return .next }
        if name.hasPrefix("python") {
            return args.contains("http.server") || args.contains("simplehttpserver") ? .pythonHTTP : .python
        }
        if name == "ruby" || name == "puma" || name == "rails" {
            return words.contains("rails") || words.contains("puma") || name != "ruby" ? .rails : .ruby
        }
        if name.hasPrefix("php") { return .php }
        return .other
    }
}

nonisolated enum BrowserTool: String, Sendable {
    case playwright, puppeteer, agentBrowser, chromeForTesting, headlessShell, chrome

    var title: String {
        switch self {
        case .playwright: "Playwright"
        case .puppeteer: "Puppeteer"
        case .agentBrowser: "agent-browser"
        case .chromeForTesting: "Chrome for Testing"
        case .headlessShell: "Headless Shell"
        case .chrome: "Headless Chrome"
        }
    }

    /// Paths and flags automation tools leave on the browser or one of its ancestors.
    static func detect(_ record: ProcessRecord, ancestors: [ProcessRecord]) -> BrowserTool {
        let own = (record.executable + " " + record.args).lowercased()
        let above = ancestors.map { $0.args.lowercased() }.joined(separator: "\n")
        if own.contains("agent-browser") || above.contains("agent-browser") { return .agentBrowser }
        if own.contains("ms-playwright") || own.contains("playwright_") || above.contains("playwright") { return .playwright }
        if own.contains("puppeteer") || above.contains("puppeteer") { return .puppeteer }
        if own.contains("chrome-headless-shell") || own.contains("headless_shell") { return .headlessShell }
        if own.contains("chrome for testing") { return .chromeForTesting }
        return .chrome
    }
}

nonisolated enum HeadlessDetection {
    /// Chrome, Chromium and their helpers, wherever they are installed.
    static func isBrowserProcess(_ record: ProcessRecord) -> Bool {
        let name = record.name.lowercased()
        return name.hasPrefix("google chrome") || name.hasPrefix("chromium") || name.hasPrefix("chrome")
            || name.contains("headless_shell") || name.hasPrefix("microsoft edge") || name.hasPrefix("brave browser")
    }

    /// A browser started with `--headless`, or from a folder automation tools download browsers into.
    static func isAutomated(_ record: ProcessRecord) -> Bool {
        guard isBrowserProcess(record) else { return false }
        let args = record.args.lowercased()
        if args.contains("--headless") { return true }
        let path = (record.executable + " " + args).lowercased()
        return ["ms-playwright", "/puppeteer", ".cache/puppeteer", "agent-browser", "chrome for testing", "chrome-headless-shell", "headless_shell"]
            .contains { path.contains($0) }
    }
}

// MARK: Parsers

/// `lsof -nP -iTCP -sTCP:LISTEN -Fpcn`: a `p` line starts a process, `c` is its command, `n` an address.
nonisolated enum ListeningPorts {
    static let arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]

    static func parse(_ output: String) -> [Int32: [Int]] {
        var result: [Int32: Set<Int>] = [:]
        var pid: Int32?
        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = line.dropFirst()
            switch tag {
            case "p": pid = Int32(value)
            case "n":
                guard let pid, let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                result[pid, default: []].insert(port)
            default: break
            }
        }
        return result.mapValues { $0.sorted() }
    }
}

/// `pmset -g assertions`: lines like `pid 812(Google Chrome): [0x…] 02:01:10 PreventUserIdleDisplaySleep named: "…"`.
nonisolated enum PowerAssertions {
    static let displaySleepTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]

    static func parse(_ output: String) -> [Int32: Set<String>] {
        var result: [Int32: Set<String>] = [:]
        for raw in output.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("pid "), let paren = line.firstIndex(of: "("),
                  let pid = Int32(line[line.index(line.startIndex, offsetBy: 4)..<paren]),
                  let bracket = line.range(of: "] ")
            else { continue }
            let rest = line[bracket.upperBound...].split(separator: " ")
            // "02:01:10 PreventUserIdleDisplaySleep named: …"
            guard rest.count >= 2 else { continue }
            result[pid, default: []].insert(String(rest[1]))
        }
        return result
    }

    static func displaySleepPIDs(_ output: String) -> Set<Int32> {
        Set(parse(output).filter { !$0.value.isDisjoint(with: displaySleepTypes) }.keys)
    }
}

// MARK: Formatting

nonisolated enum RunningFormat {
    /// "2 hr, 5 min"
    static func age(_ seconds: TimeInterval) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.days, .hours, .minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated, maximumUnitCount: 2))
    }

    static func cpu(_ percent: Double) -> String {
        percent.formatted(.number.precision(.fractionLength(percent < 10 ? 1 : 0))) + "% CPU"
    }

    static func directory(_ path: String?) -> String? {
        path.map { ($0 as NSString).abbreviatingWithTildeInPath }
    }
}
