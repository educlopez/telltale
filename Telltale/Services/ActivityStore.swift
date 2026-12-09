import Foundation

/// The activity log on disk, in `~/Library/Application Support/Telltale/Activity/`: the last fingerprint of
/// every source (`snapshot.json`) and the events found by comparing them (`events.json`, newest first, capped).
/// An actor, so fingerprints are built and files written off the main actor.
actor ActivityStore {
    let directory: URL
    let cap: Int
    private var snapshot: ActivitySnapshot?
    private var events: [ActivityEvent]?

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Telltale/Activity"), cap: Int = ActivityDiff.cap) {
        self.directory = directory
        self.cap = cap
    }

    private var snapshotURL: URL { directory.appending(path: "snapshot.json") }
    private var eventsURL: URL { directory.appending(path: "events.json") }

    func loadEvents() -> [ActivityEvent] {
        if let events { return events }
        let loaded = (try? Data(contentsOf: eventsURL)).flatMap { try? Self.decoder.decode([ActivityEvent].self, from: $0) } ?? []
        events = loaded
        return loaded
    }

    private func loadSnapshot() -> ActivitySnapshot {
        if let snapshot { return snapshot }
        let loaded = (try? Data(contentsOf: snapshotURL)).flatMap { try? Self.decoder.decode(ActivitySnapshot.self, from: $0) } ?? ActivitySnapshot()
        snapshot = loaded
        return loaded
    }

    /// Fingerprints one source (the closure runs here, off the main actor), compares it with the last
    /// time, and saves both files when anything changed. Returns every event and the new ones.
    @discardableResult
    func record(_ source: ActivitySource, now: Date = .now, _ build: @Sendable () -> [String: ActivityPrint]) throws -> (all: [ActivityEvent], new: [ActivityEvent]) {
        let prints = build()
        let current = loadSnapshot()
        let (updated, found) = ActivityDiff.apply(current, source: source, prints: prints, now: now)
        var all = loadEvents()
        guard updated != current || !found.isEmpty else { return (all, []) }
        snapshot = updated
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(updated).write(to: snapshotURL, options: .atomic)
        if !found.isEmpty {
            all = ActivityDiff.merge(all, found, cap: cap)
            events = all
            try Self.encoder.encode(all).write(to: eventsURL, options: .atomic)
        }
        return (all, found)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
