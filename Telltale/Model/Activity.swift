import CryptoKit
import Foundation

/// What a change was about.
nonisolated enum ActivityCategory: String, Codable, Sendable {
    case routine, cronJob, loginItem, systemRoutine
    case mcpServer, skill, hook, plugin, subagent, command, rule, instructions
    case worktree, shellFile, watching

    init(_ kind: FootprintKind) {
        switch kind {
        case .mcpServer: self = .mcpServer
        case .skill: self = .skill
        case .hook: self = .hook
        case .plugin: self = .plugin
        case .subagent: self = .subagent
        case .command: self = .command
        case .rule: self = .rule
        case .instructions: self = .instructions
        }
    }

    var title: String {
        switch self {
        case .routine: "Routine"
        case .cronJob: "Cron job"
        case .loginItem: "Login item"
        case .systemRoutine: "System routine"
        case .mcpServer: "MCP server"
        case .skill: "Skill"
        case .hook: "Hook"
        case .plugin: "Plugin"
        case .subagent: "Subagent"
        case .command: "Command"
        case .rule: "Rule"
        case .instructions: "Instructions"
        case .worktree: "Worktree"
        case .shellFile: "Shell file"
        case .watching: "Telltale"
        }
    }

    /// The title inside a sentence: "MCP server", "cron job".
    var phrase: String {
        self == .mcpServer ? "MCP server" : title.lowercased()
    }

    var symbol: String {
        switch self {
        case .routine: "calendar"
        case .cronJob: "terminal.fill"
        case .loginItem: "person.badge.clock.fill"
        case .systemRoutine: "gearshape.2.fill"
        case .worktree: "arrow.triangle.branch"
        case .shellFile: "apple.terminal.fill"
        case .watching: "eye.fill"
        case .mcpServer: FootprintKind.mcpServer.symbol
        case .skill: FootprintKind.skill.symbol
        case .hook: FootprintKind.hook.symbol
        case .plugin: FootprintKind.plugin.symbol
        case .subagent: FootprintKind.subagent.symbol
        case .command: FootprintKind.command.symbol
        case .rule: FootprintKind.rule.symbol
        case .instructions: FootprintKind.instructions.symbol
        }
    }
}

/// The fingerprint of one thing Telltale watches. No secret values: names, redacted text and hashes.
nonisolated struct ActivityPrint: Codable, Hashable, Sendable {
    var title: String
    var category: ActivityCategory
    var hash: String
    /// "on" or "off", for things that can be turned off.
    var state: String?
    var modified: Date?
    /// The sidebar selection that shows it.
    var target: String?
    /// The tool, repository or folder it belongs to.
    var detail: String?
    /// Shell files only: the redacted lines worth showing, to list what was added or removed.
    var lines: [String]?
}

nonisolated struct ActivityEvent: Codable, Identifiable, Hashable, Sendable {
    enum Change: String, Codable, Sendable {
        case added, removed, changed, turnedOff, turnedOn, scheduleChanged, started

        var verb: String {
            switch self {
            case .added: "Added"
            case .removed: "Removed"
            case .changed: "Changed"
            case .turnedOff: "Turned off"
            case .turnedOn: "Turned on"
            case .scheduleChanged: "Schedule changed"
            case .started: "Started watching"
            }
        }

        var symbol: String {
            switch self {
            case .added: "plus.circle.fill"
            case .removed: "minus.circle.fill"
            case .changed, .scheduleChanged: "pencil.circle.fill"
            case .turnedOff: "pause.circle.fill"
            case .turnedOn: "play.circle.fill"
            case .started: "eye.circle.fill"
            }
        }
    }

    var id: UUID = UUID()
    let date: Date
    let change: Change
    let category: ActivityCategory
    let title: String
    var detail: String?
    var target: String?
    var addedLines: [String] = []
    var removedLines: [String] = []

    /// "Added MCP server", "Schedule changed".
    var headline: String {
        switch change {
        case .started: return "Telltale started watching"
        case .scheduleChanged: return "Schedule changed"
        case .turnedOff, .turnedOn: return "\(change.verb) \(category.phrase)"
        default: return "\(change.verb) \(category.phrase)"
        }
    }
}

/// The last fingerprint of every source, as stored on disk.
nonisolated struct ActivitySnapshot: Codable, Equatable, Sendable {
    var started: Date?
    var sources: [String: [String: ActivityPrint]] = [:]
}

nonisolated enum ActivitySource: String, Sendable, CaseIterable {
    case routines, cron, loginItems, systemRoutines, agents, worktrees, shell
}

nonisolated enum ActivityDiff {
    static let cap = 2_000

    /// Compares a source's new prints with the stored ones. The first time a source is seen it only
    /// records a baseline; the first time anything is seen it adds one “Telltale started watching” event.
    static func apply(_ snapshot: ActivitySnapshot, source: ActivitySource, prints: [String: ActivityPrint], now: Date = .now) -> (ActivitySnapshot, [ActivityEvent]) {
        var updated = snapshot
        var events: [ActivityEvent] = []
        // Whole seconds, as the file stores them, so an unchanged source compares equal after a reload.
        let prints = prints.mapValues { print in
            var print = print
            print.modified = print.modified.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded(.down)) }
            return print
        }
        if updated.started == nil {
            updated.started = now
            events.append(ActivityEvent(date: now, change: .started, category: .watching, title: "Telltale"))
        }
        if let old = updated.sources[source.rawValue] {
            events += diff(old: old, new: prints, now: now)
        }
        updated.sources[source.rawValue] = prints
        return (updated, events)
    }

    static func diff(old: [String: ActivityPrint], new: [String: ActivityPrint], now: Date) -> [ActivityEvent] {
        var events: [ActivityEvent] = []
        func dated(_ print: ActivityPrint) -> Date { min(print.modified ?? now, now) }
        for key in new.keys.sorted() {
            let print = new[key]!
            guard let before = old[key] else {
                events.append(ActivityEvent(date: dated(print), change: .added, category: print.category, title: print.title,
                                            detail: print.detail, target: print.target, addedLines: print.lines ?? []))
                continue
            }
            if before.state != print.state, let state = print.state {
                events.append(ActivityEvent(date: dated(print), change: state == "off" ? .turnedOff : .turnedOn, category: print.category,
                                            title: print.title, detail: print.detail, target: print.target))
            }
            if before.hash != print.hash {
                let oldLines = before.lines ?? [], newLines = print.lines ?? []
                let added = newLines.filter { !oldLines.contains($0) }
                let removed = oldLines.filter { !newLines.contains($0) }
                events.append(ActivityEvent(date: dated(print), change: print.category == .routine || print.category == .cronJob ? .scheduleChanged : .changed,
                                            category: print.category, title: print.title, detail: print.detail, target: print.target,
                                            addedLines: added, removedLines: removed))
            }
        }
        for key in old.keys.sorted() where new[key] == nil {
            let print = old[key]!
            events.append(ActivityEvent(date: now, change: .removed, category: print.category, title: print.title,
                                        detail: print.detail, target: nil, removedLines: print.lines ?? []))
        }
        return events
    }

    /// Newest first, at most `cap` events.
    static func merge(_ existing: [ActivityEvent], _ incoming: [ActivityEvent], cap: Int = cap) -> [ActivityEvent] {
        let all = (existing + incoming).sorted { $0.date > $1.date }
        return Array(all.prefix(cap))
    }
}

// MARK: Prints for each source

nonisolated extension ActivityPrint {
    static func routines(_ items: [AgentItem]) -> [String: ActivityPrint] {
        Dictionary(items.map { item in
            let definition = item.definition
            let hash = StableHash.hex(ScheduleDescription.describe(definition.triggers) + "|" + definition.target)
            return (definition.label, ActivityPrint(title: definition.displayName, category: .routine, hash: hash,
                                                    state: item.isDisabled ? "off" : "on",
                                                    modified: fileDate(definition.plistURL.path), target: definition.label,
                                                    detail: definition.label))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func cron(_ jobs: [CronJob]) -> [String: ActivityPrint] {
        // Keyed by the command's SHA-256, so editing a job's schedule reads as a change, not a removal and
        // an addition, and the command itself (which may hold a token) is never written to disk.
        Dictionary(jobs.map { job in
            (cronKey(job.command), ActivityPrint(title: job.displayName, category: .cronJob, hash: StableHash.hex(job.expression),
                                                 target: job.id, detail: job.expression))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func cronKey(_ command: String) -> String {
        "cron:" + SHA256.hash(data: Data(command.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func loginItems(_ items: [BackgroundItem]) -> [String: ActivityPrint] {
        Dictionary(items.map { item in
            (item.identifier.isEmpty ? item.displayName : item.identifier,
             ActivityPrint(title: item.displayName, category: .loginItem, hash: StableHash.hex(item.path ?? ""),
                           state: item.isEnabled ? "on" : "off", target: SectionID.loginItems, detail: item.parentName))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func systemRoutines(_ routines: [SystemRoutine]) -> [String: ActivityPrint] {
        Dictionary(routines.map { routine in
            (routine.id, ActivityPrint(title: routine.definition.displayName, category: .systemRoutine,
                                       hash: StableHash.hex(ScheduleDescription.describe(routine.definition.triggers) + "|" + routine.definition.target),
                                       modified: fileDate(routine.definition.plistURL.path), target: routine.id, detail: routine.definition.label))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func agents(_ tools: [AgentTool]) -> [String: ActivityPrint] {
        var result: [String: ActivityPrint] = [:]
        for tool in tools {
            for item in tool.items {
                let where_ = item.scope.map { "\(tool.name), \(($0 as NSString).lastPathComponent)" } ?? tool.name
                result[item.id] = ActivityPrint(title: item.name, category: ActivityCategory(item.kind), hash: StableHash.hex(item.fingerprint),
                                                state: item.isEnabled ? "on" : "off", modified: item.modified,
                                                target: SectionID.agentTool(tool.id), detail: where_)
            }
        }
        return result
    }

    static func worktrees(_ worktrees: [Worktree]) -> [String: ActivityPrint] {
        Dictionary(worktrees.map { tree in
            (tree.path, ActivityPrint(title: tree.branch ?? tree.name, category: .worktree, hash: StableHash.hex(tree.branch ?? ""),
                                      modified: fileDate(tree.path), target: SectionID.worktrees,
                                      detail: "\(tree.repositoryName) · \(WorktreeFormat.path(tree.path))"))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func shell(_ files: [ShellFile]) -> [String: ActivityPrint] {
        Dictionary(files.map { file in
            (file.path, ActivityPrint(title: file.name, category: .shellFile, hash: file.contentHash, modified: file.modified,
                                      target: SectionID.shell, detail: file.sourcedBy.map { "Sourced by \(($0 as NSString).abbreviatingWithTildeInPath)" },
                                      lines: file.lines.map(\.text)))
        }, uniquingKeysWith: { first, _ in first })
    }

    static func fileDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
