import Foundation

nonisolated struct LogSnapshot: Equatable, Sendable {
    let path: String
    let text: String
    let modified: Date?
    let size: Int
    let exists: Bool
}

nonisolated enum LogReader {
    /// Reads the end of a log file. Long logs only show their last `maxBytes`.
    @concurrent
    static func tail(_ path: String, maxBytes: Int = 64 * 1024) async -> LogSnapshot {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attributes?[.size] as? Int) ?? 0
        let modified = attributes?[.modificationDate] as? Date
        guard let handle = FileHandle(forReadingAtPath: path) else {
            return LogSnapshot(path: path, text: "", modified: nil, size: 0, exists: false)
        }
        defer { try? handle.close() }
        let offset = UInt64(max(0, size - maxBytes))
        try? handle.seek(toOffset: offset)
        let data = (try? handle.readToEnd()) ?? Data()
        var text = String(decoding: data, as: UTF8.self)
        if offset > 0, let firstBreak = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: firstBreak)...])
        }
        return LogSnapshot(path: path, text: stripANSI(text), modified: modified, size: size, exists: true)
    }

    static func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Progress bars and colour codes are noise in a viewer.
    static func stripANSI(_ text: String) -> String {
        text.replacing(#/\u{1B}\[[0-9;]*[A-Za-z]/#, with: "")
    }
}
