import Foundation

/// Run history on disk: one JSON file per routine in `~/Library/Application Support/Telltale/History/`.
/// An actor, so polling and the log backfill never write the same file at once, and never on the main actor.
actor HistoryStore {
    let directory: URL
    let cap: Int

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Telltale/History"), cap: Int = RunHistory.cap) {
        self.directory = directory
        self.cap = cap
    }

    nonisolated func fileURL(for label: String) -> URL {
        let safe = label.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return directory.appending(path: "\(safe).json")
    }

    func load(_ label: String) -> [RunRecord] {
        guard let data = try? Data(contentsOf: fileURL(for: label)) else { return [] }
        return (try? Self.decoder.decode([RunRecord].self, from: data)) ?? []
    }

    func loadAll(_ labels: some Sequence<String>) -> [String: [RunRecord]] {
        var result: [String: [RunRecord]] = [:]
        for label in labels {
            let records = load(label)
            if !records.isEmpty { result[label] = records }
        }
        return result
    }

    /// Merges new records into each routine's file and returns the updated lists.
    @discardableResult
    func add(_ incoming: [String: [RunRecord]]) throws -> [String: [RunRecord]] {
        var updated: [String: [RunRecord]] = [:]
        for (label, records) in incoming where !records.isEmpty {
            let existing = load(label)
            let merged = RunHistory.merge(existing, records, cap: cap)
            updated[label] = merged
            guard merged != existing else { continue }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Self.encoder.encode(merged).write(to: fileURL(for: label), options: .atomic)
        }
        return updated
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
