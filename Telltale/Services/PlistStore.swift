import Foundation

/// Reads and writes agent plists, keeping a backup of every version it replaces.
nonisolated struct PlistStore: Sendable {
    let directory: URL
    let backupDirectory: URL

    init(
        directory: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents"),
        backupDirectory: URL = URL.applicationSupportDirectory.appending(path: "Telltale/Backups")
    ) {
        self.directory = directory
        self.backupDirectory = backupDirectory
    }

    func loadAll() -> [AgentDefinition] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "plist" }
            .compactMap { url in
                guard let dict = try? Self.readDictionary(at: url) else { return nil }
                return AgentDefinition(plist: dict, url: url)
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    static func readDictionary(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return dict
    }

    /// Replaces only the trigger keys and leaves every other key as it was.
    func save(_ triggers: Triggers, for agent: AgentDefinition) throws {
        var dict = try Self.readDictionary(at: agent.plistURL)
        try backup(agent)

        Self.apply(triggers, to: &dict)

        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: agent.plistURL, options: .atomic)
    }

    /// Writes the schedule keys into a plist dictionary. The only place that knows their layout.
    static func apply(_ triggers: Triggers, to dict: inout [String: Any]) {
        dict.removeValue(forKey: "StartCalendarInterval")
        dict.removeValue(forKey: "StartInterval")
        switch triggers.calendar.count {
        case 0: break
        case 1: dict["StartCalendarInterval"] = triggers.calendar[0].plistValue
        default: dict["StartCalendarInterval"] = triggers.calendar.map(\.plistValue)
        }
        if let interval = triggers.interval, interval > 0 { dict["StartInterval"] = interval }
        dict["RunAtLoad"] = triggers.runAtLoad
    }

    /// Writes a new routine's plist. Refuses to replace a file that is already there.
    @discardableResult
    func create(_ draft: RoutineDraft, logDirectory: URL) throws -> URL {
        let url = draft.plistURL(in: directory)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // launchd creates the log files but not the folder they live in.
        try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: draft.plist(logDirectory: logDirectory), format: .xml, options: 0)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// Only plists that live directly in this store's folder can be deleted from Telltale.
    func owns(_ agent: AgentDefinition) -> Bool {
        agent.plistURL.deletingLastPathComponent().resolvingSymlinksInPath().path == directory.resolvingSymlinksInPath().path
    }

    /// Moves a routine's plist to the Trash, so a deletion can be undone from Finder.
    func moveToTrash(_ agent: AgentDefinition, using trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        guard owns(agent) else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: agent.plistURL.path]) }
        try trash(agent.plistURL)
    }

    @discardableResult
    func backup(_ agent: AgentDefinition) throws -> URL {
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).dateTimeSeparator(.standard))
            .replacingOccurrences(of: ":", with: "")
        let destination = backupDirectory.appending(path: "\(agent.label)_\(stamp).plist")
        try FileManager.default.copyItem(at: agent.plistURL, to: destination)
        return destination
    }
}
