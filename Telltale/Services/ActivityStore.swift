import Foundation

/// The activity log on disk, in `~/Library/Application Support/Telltale/Activity/activity.json`: the last
/// fingerprint of every source and the events found by comparing them (newest first, capped), in one file.
/// One file written atomically (a temporary file renamed over the old one), so the baseline and the events
/// can never disagree. An actor, so fingerprints are built and the file written off the main actor.
actor ActivityStore {
    let directory: URL
    let cap: Int
    private var state: State?

    struct State: Codable, Equatable {
        var snapshot = ActivitySnapshot()
        var events: [ActivityEvent] = []
    }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Telltale/Activity"), cap: Int = ActivityDiff.cap) {
        self.directory = directory
        self.cap = cap
    }

    var fileURL: URL { directory.appending(path: "activity.json") }

    private func load() -> State {
        if let state { return state }
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? Self.decoder.decode(State.self, from: $0) } ?? State()
        state = loaded
        return loaded
    }

    func loadEvents() -> [ActivityEvent] { load().events }

    /// Fingerprints one source (the closure runs here, off the main actor), compares it with the last
    /// time, and saves when anything changed. Returns every event and the new ones. When the write fails
    /// it throws and keeps the old baseline in memory, so the same changes are found again next time.
    @discardableResult
    func record(_ source: ActivitySource, now: Date = .now, _ build: @Sendable () -> [String: ActivityPrint]) throws -> (all: [ActivityEvent], new: [ActivityEvent]) {
        let prints = build()
        let current = load()
        let (snapshot, found) = ActivityDiff.apply(current.snapshot, source: source, prints: prints, now: now)
        guard snapshot != current.snapshot || !found.isEmpty else { return (current.events, []) }
        let next = State(snapshot: snapshot, events: found.isEmpty ? current.events : ActivityDiff.merge(current.events, found, cap: cap))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(next).write(to: fileURL, options: .atomic)
        state = next
        return (next.events, found)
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
