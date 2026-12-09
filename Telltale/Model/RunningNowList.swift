import Foundation

// MARK: Helpers

/// Processes that run next to your work but are not something you started on purpose:
/// telemetry flushers, MCP servers, language servers and editor helpers.
nonisolated enum HelperRole: String, Sendable {
    case telemetry, mcpServer, languageServer, editorHelper, toolDaemon

    var title: String {
        switch self {
        case .telemetry: "Telemetry"
        case .mcpServer: "MCP Server"
        case .languageServer: "Language Server"
        case .editorHelper: "Editor Helper"
        case .toolDaemon: "Tool Daemon"
        }
    }

    var symbol: String {
        switch self {
        case .telemetry: "chart.bar.xaxis"
        case .mcpServer: "puzzlepiece.extension.fill"
        case .languageServer: "text.cursor"
        case .editorHelper: "hammer.fill"
        case .toolDaemon: "gearshape.2.fill"
        }
    }

    static func detect(_ record: ProcessRecord) -> HelperRole? {
        let args = record.args.lowercased()
        if args.contains("detached-flush") || args.contains("/telemetry/") || args.contains("telemetry-flush") { return .telemetry }
        let words = args.split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init)
        let mcpWord = words.contains { $0 == "mcp" || $0 == "mcp.js" || $0.hasPrefix("mcp-") || $0.hasSuffix("-mcp") || $0.hasSuffix("_mcp") || $0.hasSuffix("-mcp.js") }
        if mcpWord || args.contains("--mcp") || args.contains("@modelcontextprotocol") || args.contains("mcp-server") || args.contains("mcp_server") {
            return .mcpServer
        }
        let languageServers = ["language-server", "languageserver", "tsserver", "gopls", "rust-analyzer", "pyright", "sourcekit-lsp",
                               "lsp-proxy", "--lsp", "vtsls", "eslint_d", "prettierd"]
        if languageServers.contains(where: args.contains) { return .languageServer }
        let editors = [".vscode/extensions", ".cursor/extensions", ".vscode-server", ".windsurf/extensions", "jetbrains"]
        if editors.contains(where: args.contains) { return .editorHelper }
        // Daemons that build tools start once and keep on purpose (adb, Watchman, Gradle, Turborepo, Nx, esbuild).
        let name = record.name.lowercased()
        let daemons = ["fork-server", "gradledaemon", "kotlincompiledaemon", "turbo daemon", "nx/src/daemon", "esbuild --service"]
        if name == "watchman" || name == "adb" || daemons.contains(where: args.contains) { return .toolDaemon }
        return nil
    }
}

// MARK: Items

nonisolated struct RunningItem: Identifiable, Equatable, Sendable {
    enum Category: String, Sendable { case server, browser, job, helper }

    /// The pid plus the start time, so a reused pid is never mistaken for the old process.
    var id: String { "\(pid)-\(startTime)" }
    let category: Category
    let pid: Int32
    let startTime: Int
    let name: String
    let command: String
    let executable: String
    var ports: [Int] = []
    var kind: ServerKind?
    var tool: BrowserTool?
    var helperRole: HelperRole?
    let directory: String?
    let elapsed: TimeInterval
    /// Total for a browser and its helpers.
    let cpu: Double
    /// Helpers and renderers under a browser.
    var helperCount = 0
    var holdsDisplaySleep = false
    let starter: Starter
    /// The terminal or agent session that started it is gone: launchd adopted it, or the shell it ran in.
    var isLeftBehind = false
    /// False for anything Telltale must never signal: other users, root, system, Telltale and its parents.
    let canStop: Bool

    var title: String {
        switch category {
        case .server: kind?.title ?? name
        case .browser: tool.map { $0 == .chrome || $0 == .headlessShell || $0 == .chromeForTesting ? $0.title : "\($0.title) Browser" } ?? name
        case .job, .helper: command
        }
    }

    var symbol: String {
        switch category {
        case .server: kind?.symbol ?? "network"
        case .browser: "globe"
        case .job: "terminal.fill"
        case .helper: helperRole?.symbol ?? "gearshape.2.fill"
        }
    }

    /// A headless browser that has been up for half an hour or keeps the display awake.
    var needsWarning: Bool { category == .browser && (holdsDisplaySleep || elapsed > 30 * 60) }

    var portsText: String { ports.map { ":\($0)" }.joined(separator: " ") }

    /// What Hide remembers: the kind, the command with its numbers (ports, pids) blanked, and the folder,
    /// so the same server started again tomorrow stays hidden.
    var hideKey: String {
        let signature = command.replacingOccurrences(of: "[0-9]+", with: "#", options: .regularExpression)
        let kindName = kind?.rawValue ?? helperRole?.rawValue ?? tool?.rawValue ?? ""
        return [category.rawValue, kindName, signature, directory ?? ""].joined(separator: "|")
    }
}

nonisolated struct RunningSnapshot: Equatable, Sendable {
    var servers: [RunningItem] = []
    var browsers: [RunningItem] = []
    var jobs: [RunningItem] = []
    /// Telemetry, MCP servers and language servers: shown collapsed, never in the counts.
    var others: [RunningItem] = []

    static let empty = RunningSnapshot()

    /// Servers, browsers and jobs; not the helpers under Other Processes.
    var main: [RunningItem] { servers + browsers + jobs }
    var all: [RunningItem] { main + others }
    var count: Int { main.count }
    var isEmpty: Bool { main.isEmpty }
    var warnings: [RunningItem] { browsers.filter(\.needsWarning) }
    var leftBehindCount: Int { main.filter(\.isLeftBehind).count }

    /// What the sidebar badge counts: what was left behind, and headless browsers worth a look.
    var attentionCount: Int { Set(main.filter { $0.isLeftBehind || $0.needsWarning }.map(\.id)).count }

    /// "3 servers · 1 headless browser · 1 long job"
    var summary: String {
        var parts: [String] = []
        if !servers.isEmpty { parts.append(servers.count == 1 ? "1 server" : "\(servers.count) servers") }
        if !browsers.isEmpty { parts.append(browsers.count == 1 ? "1 headless browser" : "\(browsers.count) headless browsers") }
        if !jobs.isEmpty { parts.append(jobs.count == 1 ? "1 long job" : "\(jobs.count) long jobs") }
        return parts.isEmpty ? "Nothing running" : parts.joined(separator: " · ")
    }

    /// The summary with what was left behind first: "2 left behind · 3 servers · 1 long job".
    var headline: String {
        leftBehindCount == 0 || isEmpty ? summary : "\(leftBehindCount) left behind · \(summary)"
    }

    func item(withID id: String) -> RunningItem? { all.first { $0.id == id } }

    func filtered(_ isIncluded: (RunningItem) -> Bool) -> RunningSnapshot {
        RunningSnapshot(servers: servers.filter(isIncluded), browsers: browsers.filter(isIncluded),
                        jobs: jobs.filter(isIncluded), others: others.filter(isIncluded))
    }

    func removing(_ ids: Set<String>) -> RunningSnapshot { filtered { !ids.contains($0.id) } }
    func removing(_ id: String) -> RunningSnapshot { removing([id]) }

    /// Left-behind items first, keeping the order within each part.
    static func leftBehindFirst(_ items: [RunningItem]) -> [RunningItem] {
        items.filter(\.isLeftBehind) + items.filter { !$0.isLeftBehind }
    }
}

// MARK: Projects

/// Several processes that share a working folder, shown as one row for the project.
nonisolated struct RunningGroup: Identifiable, Equatable, Sendable {
    let directory: String
    let items: [RunningItem]

    var id: String { "group:\(directory)" }
    var name: String { (directory as NSString).lastPathComponent.isEmpty ? directory : (directory as NSString).lastPathComponent }
    var ports: [Int] { items.flatMap(\.ports).sorted() }
    var leftBehindCount: Int { items.filter(\.isLeftBehind).count }
    var stoppable: [RunningItem] { items.filter(\.canStop) }
    var cpu: Double { items.reduce(0) { $0 + $1.cpu } }
}

nonisolated enum RunningEntry: Identifiable, Equatable, Sendable {
    case single(RunningItem)
    case group(RunningGroup)

    var id: String {
        switch self {
        case .single(let item): item.id
        case .group(let group): group.id
        }
    }

    /// One entry per process, except that processes sharing a folder become one project group,
    /// placed where its first process was.
    static func entries(_ items: [RunningItem]) -> [RunningEntry] {
        var byFolder: [String: [RunningItem]] = [:]
        for item in items { if let folder = item.directory { byFolder[folder, default: []].append(item) } }
        var placed = Set<String>()
        var result: [RunningEntry] = []
        for item in items {
            if let folder = item.directory, let members = byFolder[folder], members.count > 1 {
                if placed.insert(folder).inserted { result.append(.group(RunningGroup(directory: folder, items: members))) }
            } else {
                result.append(.single(item))
            }
        }
        return result
    }
}

// MARK: Safety

nonisolated enum ProcessGuard {
    /// Where macOS keeps its own daemons and agents. `/usr/bin` and `/bin` are left out on purpose:
    /// `python3 -m http.server` or `sleep` started from a terminal live there and are the user's.
    static let systemPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]

    static func isSystem(_ record: ProcessRecord) -> Bool {
        systemPrefixes.contains { record.executable.hasPrefix($0) }
    }

    /// Telltale signals a process only when the user owns it, it is not root or part of macOS,
    /// it is not Telltale or one of Telltale’s parents, and it is not an agent CLI or a terminal.
    static func canSignal(_ record: ProcessRecord, currentUID: UInt32, ownPID: Int32, ownAncestors: Set<Int32>) -> Bool {
        record.pid > 1
            && record.uid == currentUID && record.uid != 0
            && record.pid != ownPID
            && !ownAncestors.contains(record.pid)
            && !isSystem(record)
            && Starter.recognize(record) == nil
    }
}

// MARK: Building the list

nonisolated struct RunningNowBuilder {
    let tree: ProcessTree
    let listeners: [Int32: [Int]]
    let displaySleepPIDs: Set<Int32>
    /// Pids of the launchd routines Telltale knows, with the name to show.
    let routines: [Int32: String]
    let currentUID: UInt32
    let ownPID: Int32
    let longJobThreshold: TimeInterval
    let directory: @Sendable (Int32) -> String?
    let startTime: @Sendable (Int32) -> Int

    static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "dash", "tcsh", "csh", "ksh", "nu", "login"]
    /// Interactive programs a person keeps open on purpose; never listed while their session is alive.
    static let interactive: Set<String> = [
        "vim", "nvim", "vi", "nano", "emacs", "less", "more", "man", "top", "htop", "btop", "ssh", "mosh", "tmux", "screen",
        "lazygit", "fzf", "watch", "tail", "caffeinate", "sudo", "su", "script",
    ]
    /// Runtimes worth showing when their shell is gone and launchd adopted them.
    static let runtimes: Set<String> = ["node", "python", "python3", "ruby", "php", "deno", "bun", "npm", "npx", "pnpm", "yarn", "java", "go", "cargo", "sleep"]
    /// Short pipeline tools (`rg … | head`): normal while an agent waits on them, stuck once their shell is gone.
    static let pipeTools: Set<String> = ["rg", "grep", "egrep", "head", "tail", "cat", "sed", "awk", "sort", "uniq", "wc", "cut", "tr",
                                         "xargs", "jq", "tee", "find", "fd", "less", "more"]
    /// A left-behind job shows up after this long, whatever the long-job setting says.
    static let leftBehindMinimum: TimeInterval = 10 * 60

    var ownAncestors: Set<Int32> { Set(tree.ancestors(of: ownPID).map(\.pid)) }

    func build() -> RunningSnapshot {
        let ownAncestors = ownAncestors
        let browsers = buildBrowsers(ownAncestors: ownAncestors)
        let browserFamily = Set(browsers.flatMap { [$0.pid] + tree.descendants(of: $0.pid).map(\.pid) })
        var others: [RunningItem] = []
        let servers = buildServers(ownAncestors: ownAncestors, skipping: browserFamily, others: &others)
        var related = Set<Int32>()
        for item in servers + browsers + others {
            related.insert(item.pid)
            related.formUnion(tree.ancestors(of: item.pid).map(\.pid))
        }
        let shown = Set((servers + browsers + others).map(\.pid))
        let jobs = buildJobs(ownAncestors: ownAncestors, related: related, shown: shown, others: &others)
        return RunningSnapshot(
            servers: RunningSnapshot.leftBehindFirst(servers),
            browsers: RunningSnapshot.leftBehindFirst(browsers),
            jobs: RunningSnapshot.leftBehindFirst(jobs),
            others: RunningSnapshot.leftBehindFirst(others.sorted { $0.elapsed > $1.elapsed })
        )
    }

    /// Its session is gone: walking up, Telltale reaches launchd without meeting an agent, a terminal,
    /// a routine or an app, so whatever started it has exited.
    func isLeftBehind(_ record: ProcessRecord, starter: Starter) -> Bool {
        guard starter == .unknown, routines[record.pid] == nil else { return false }
        let chain = [record] + tree.ancestors(of: record.pid)
        guard let top = chain.last, top.ppid <= 1 else { return false }
        return !chain.contains { $0.isInsideApp || ProcessGuard.isSystem($0) || routines[$0.pid] != nil || $0.uid != currentUID }
    }

    private func isOwnFamily(_ pid: Int32, _ ownAncestors: Set<Int32>) -> Bool {
        pid == ownPID || ownAncestors.contains(pid)
    }

    private func buildServers(ownAncestors: Set<Int32>, skipping: Set<Int32>, others: inout [RunningItem]) -> [RunningItem] {
        var servers: [RunningItem] = []
        for (pid, ports) in listeners {
            guard let record = tree[pid], record.uid == currentUID, !skipping.contains(pid),
                  !isOwnFamily(pid, ownAncestors), !ProcessGuard.isSystem(record), Starter.recognize(record) == nil
            else { continue }
            let kind = ServerKind.classify(record)
            let starter = Starter.attribute(pid, in: tree, routines: routines)
            let leftBehind = isLeftBehind(record, starter: starter)
            let role = HelperRole.detect(record)
            // An app's own listener (AirPlay, Spotify) is not something you started; show it only when it
            // is a known server, a helper, something left behind, or what a terminal, agent or routine started.
            if kind == .other && role == nil && starter == .unknown && !leftBehind { continue }
            // An app's bundled runtime (Raycast's node in Application Support) belongs to the app, unless you
            // started it. A server you run in an editor's terminal (a shell between it and the app) stays.
            let ownedByApp = record.isInsideApp || record.executable.contains("/Library/Application Support/")
            if ownedByApp && ![.docker, .postgres, .redis].contains(kind) && !starter.isAgent && !starter.isTerminal { continue }
            var item = makeItem(role == nil ? .server : .helper, record, starter: starter, ownAncestors: ownAncestors)
            item.ports = ports
            if let role {
                item.helperRole = role
                others.append(item)
            } else {
                item.kind = kind
                servers.append(item)
            }
        }
        return servers.sorted { ($0.ports.first ?? 0, $0.pid) < ($1.ports.first ?? 0, $1.pid) }
    }

    private func buildBrowsers(ownAncestors: Set<Int32>) -> [RunningItem] {
        let automated = tree.records.values.filter { $0.uid == currentUID && HeadlessDetection.isAutomated($0) }
        let pids = Set(automated.map(\.pid))
        return automated.compactMap { record -> RunningItem? in
            // Only the top browser; helpers and renderers are grouped under it.
            if let parent = tree[record.ppid], pids.contains(parent.pid) || HeadlessDetection.isBrowserProcess(parent) { return nil }
            guard !isOwnFamily(record.pid, ownAncestors) else { return nil }
            return top(record, ownAncestors)
        }
        .sorted { $0.elapsed > $1.elapsed }
    }

    private func top(_ record: ProcessRecord, _ ownAncestors: Set<Int32>) -> RunningItem {
        let helpers = tree.descendants(of: record.pid)
        let group = [record] + helpers
        let starter = Starter.attribute(record.pid, in: tree, routines: routines)
        var item = makeItem(.browser, record, starter: starter, ownAncestors: ownAncestors, cpu: group.reduce(0) { $0 + $1.cpu })
        item.tool = BrowserTool.detect(record, ancestors: tree.ancestors(of: record.pid))
        item.helperCount = helpers.count
        item.holdsDisplaySleep = group.contains { displaySleepPIDs.contains($0.pid) }
        return item
    }

    private func buildJobs(ownAncestors: Set<Int32>, related: Set<Int32>, shown: Set<Int32>, others: inout [RunningItem]) -> [RunningItem] {
        let candidates = tree.records.values.filter { isJobCandidate($0, ownAncestors: ownAncestors, related: related, shown: shown) }
        let candidatePIDs = Set(candidates.map(\.pid))
        var jobs: [RunningItem] = []
        for record in candidates {
            // Keep the topmost: `npm run watch` rather than the node process it started.
            guard !tree.ancestors(of: record.pid).contains(where: { candidatePIDs.contains($0.pid) }) else { continue }
            let starter = Starter.attribute(record.pid, in: tree, routines: routines)
            if let role = HelperRole.detect(record) {
                var item = makeItem(.helper, record, starter: starter, ownAncestors: ownAncestors)
                item.helperRole = role
                others.append(item)
            } else {
                jobs.append(makeItem(.job, record, starter: starter, ownAncestors: ownAncestors))
            }
        }
        return jobs.sorted { $0.elapsed > $1.elapsed }
    }

    private func isJobCandidate(_ record: ProcessRecord, ownAncestors: Set<Int32>, related: Set<Int32>, shown: Set<Int32>) -> Bool {
        guard record.uid == currentUID, !isOwnFamily(record.pid, ownAncestors),
              !related.contains(record.pid), routines[record.pid] == nil, !ProcessGuard.isSystem(record),
              Starter.recognize(record) == nil, !record.isInsideApp
        else { return false }
        // Not inside a server or a browser that is already listed.
        if tree.ancestors(of: record.pid).contains(where: { shown.contains($0.pid) }) { return false }
        let name = record.name.lowercased()
        if Self.shells.contains(name) || HeadlessDetection.isBrowserProcess(record) { return false }
        let parentIsShell = tree[record.ppid].map { Self.shells.contains($0.name.lowercased()) } ?? false
        let starter = Starter.attribute(record.pid, in: tree, routines: routines)
        let isPipeTool = Self.pipeTools.contains(name)

        if isLeftBehind(record, starter: starter) {
            guard record.elapsed >= Self.leftBehindMinimum else { return false }
            // launchd adopted it: a runtime, a stuck pipe or a helper, not some daemon of an app.
            if record.ppid <= 1 { return Self.runtimes.contains(name) || isPipeTool || HelperRole.detect(record) != nil }
            return parentIsShell
        }
        guard record.elapsed >= longJobThreshold, parentIsShell, !Self.interactive.contains(name) else { return false }
        // An agent waiting on `rg … | head` is still working; that is not a forgotten job.
        if starter.isAgent && isPipeTool { return false }
        return starter.isAgent || starter.isTerminal
    }

    private func makeItem(_ category: RunningItem.Category, _ record: ProcessRecord, starter: Starter, ownAncestors: Set<Int32>, cpu: Double? = nil) -> RunningItem {
        var item = RunningItem(
            category: category, pid: record.pid, startTime: startTime(record.pid), name: record.name,
            command: record.shortCommand, executable: record.executable, directory: directory(record.pid),
            elapsed: record.elapsed, cpu: cpu ?? record.cpu, starter: starter,
            canStop: ProcessGuard.canSignal(record, currentUID: currentUID, ownPID: ownPID, ownAncestors: ownAncestors)
        )
        item.isLeftBehind = isLeftBehind(record, starter: starter)
        return item
    }
}
