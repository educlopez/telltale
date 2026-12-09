import Foundation

/// Reads the shell startup files in the home folder, and the files they source, one level down.
/// Read-only: Telltale never edits them.
nonisolated enum ShellStartupReader {
    @concurrent
    static func read(home: String = FileManager.default.homeDirectoryForCurrentUser.path) async -> [ShellFile] {
        var files: [ShellFile] = []
        var seen = Set<String>()
        for name in ShellStartup.fileNames {
            let path = (home as NSString).appendingPathComponent(name)
            guard let text = text(at: path), seen.insert(path).inserted else { continue }
            files.append(ShellStartup.file(path: path, text: text, modified: modified(path)))
            // One level down: the files this one sources, when the path is plain enough to know.
            for line in text.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                // Not from folders behind a privacy prompt: opening a file there waits for the user.
                guard let sourced = ShellStartup.sourcedPath(line.trimmingCharacters(in: .whitespaces), home: home),
                      !FootprintScanner.Reader(home: home).isProtected(sourced),
                      seen.insert(sourced).inserted, let inner = self.text(at: sourced) else { continue }
                files.append(ShellStartup.file(path: sourced, text: inner, modified: modified(sourced), sourcedBy: path))
            }
        }
        return files
    }

    /// Text files only, up to 1 MB: a sourced path can point anywhere.
    private static func text(at path: String) -> String? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue,
              let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int, size < 1_000_000,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func modified(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}
