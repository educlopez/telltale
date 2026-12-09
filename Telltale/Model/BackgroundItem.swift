import Foundation

/// A login item or background item as Background Task Management records it: the same list
/// System Settings shows under General > Login Items & Extensions.
nonisolated struct BackgroundItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        /// An app that opens at login (System Settings' "Open at Login" list).
        case app
        /// A helper app inside another app that opens at login.
        case loginItem
        /// A launchd agent registered through ServiceManagement, or a plist in a LaunchAgents folder.
        case agent
        /// A launchd daemon, which runs as root.
        case daemon
        /// Background work an app registers without a plist of its own.
        case backgroundTask

        var title: String {
            switch self {
            case .app: "App"
            case .loginItem: "Login Item"
            case .agent: "Agent"
            case .daemon: "Daemon"
            case .backgroundTask: "Background Task"
            }
        }
    }

    let id: String
    let name: String
    let kind: Kind
    /// Installed as a plain plist rather than through ServiceManagement.
    let isLegacy: Bool
    let isEnabled: Bool
    let identifier: String
    let parentIdentifier: String?
    let developer: String?
    let bundleIdentifier: String?
    /// The app, helper or plist, as an absolute path.
    var path: String?
    let executablePath: String?
    /// Filled in from the parent record: the app that installed the item.
    var parentName: String?
    var parentPath: String?

    /// Readable name: legacy agents are often named after their interpreter ("zsh"), so the plist's label reads better.
    var displayName: String {
        if isLegacy, let path, path.hasSuffix(".plist") {
            let label = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let last = label.split(separator: ".").last.map(String.init) ?? label
            return last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalizedFirst
        }
        if kind == .backgroundTask, let parentName { return parentName }
        return name
    }

    /// The app whose icon stands for this item.
    var iconPath: String? {
        if let path, path.hasSuffix(".app") { return path }
        return parentPath
    }

    var opensAtLogin: Bool { kind == .app && isEnabled }
}

/// Parses `sfltool dumpbtm`. The tool prints one block per user ("Records for UID 501") and one
/// numbered record per item with "Key: value" lines.
nonisolated enum BackgroundItemParser {
    /// `home` replaces the "/Users/<uid>/" that the database writes instead of the home folder.
    static func parse(_ text: String, uid: uid_t, home: String = NSHomeDirectory()) -> [BackgroundItem] {
        var records: [[String: String]] = []
        var current: [String: String]?
        var inUserSection = false
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Records for UID ") {
                if let current { records.append(current) }
                current = nil
                inUserSection = line.hasPrefix("Records for UID \(uid) ")
                continue
            }
            guard inUserSection else { continue }
            if line.firstMatch(of: /^#\d+:$/) != nil {
                if let current { records.append(current) }
                current = [:]
                continue
            }
            guard current != nil, let colon = line.range(of: ": ") else { continue }
            let key = String(line[..<colon.lowerBound])
            // Only the first value counts: "Embedded Item Identifiers" lists start with "#1: …".
            if !key.hasPrefix("#"), current?[key] == nil {
                current?[key] = String(line[colon.upperBound...])
            }
        }
        if let current { records.append(current) }

        var items = records.compactMap(item)
        let uidHome = "/Users/\(uid)/"
        for index in items.indices {
            if let path = items[index].path, path.hasPrefix(uidHome) {
                items[index].path = (home as NSString).appendingPathComponent(String(path.dropFirst(uidHome.count)))
            }
        }
        let parents = Dictionary(items.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        for index in items.indices {
            guard let parentID = items[index].parentIdentifier, let parent = parents[parentID] else { continue }
            items[index].parentName = parent.name
            items[index].parentPath = parent.path
            // Helpers inside an app are recorded relative to it: "Contents/Library/LoginItems/Helper.app".
            if let path = items[index].path, !path.hasPrefix("/"), let base = parent.path {
                items[index].path = (base as NSString).appendingPathComponent(path)
            }
        }
        return items
    }

    private static func item(_ record: [String: String]) -> BackgroundItem? {
        guard let id = record["UUID"], let type = record["Type"], let kind = kind(type) else { return nil }
        let disposition = record["Disposition"] ?? ""
        return BackgroundItem(
            id: id,
            name: value(record["Name"]) ?? value(record["Bundle Identifier"]) ?? "Unknown",
            kind: kind,
            isLegacy: type.hasPrefix("legacy"),
            isEnabled: disposition.contains("[enabled") || disposition.contains(" enabled"),
            identifier: record["Identifier"] ?? id,
            parentIdentifier: value(record["Parent Identifier"]),
            developer: value(record["Developer Name"]),
            bundleIdentifier: value(record["Bundle Identifier"]),
            path: value(record["URL"]).map(path),
            executablePath: value(record["Executable Path"])
        )
    }

    /// "legacy agent (0x10008)" gives `.agent`. Quick Look, Spotlight and Dock tile plug-ins are not background items.
    static func kind(_ type: String) -> BackgroundItem.Kind? {
        let name = type.split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? type
        switch name {
        case "app": return .app
        case "login item": return .loginItem
        case "agent", "legacy agent": return .agent
        case "daemon", "legacy daemon": return .daemon
        case "background tasks", "background task": return .backgroundTask
        default: return nil
        }
    }

    private static func value(_ text: String?) -> String? {
        guard let text, !text.isEmpty, text != "(null)" else { return nil }
        return text
    }

    /// URLs come as plain paths, relative paths, or `file://` URLs.
    private static func path(_ url: String) -> String {
        if url.hasPrefix("file://"), let parsed = URL(string: url) { return parsed.path }
        return url
    }
}
