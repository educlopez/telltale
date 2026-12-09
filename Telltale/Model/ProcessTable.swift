import Foundation

/// One line of `ps -A -ww -o pid=,ppid=,uid=,etime=,%cpu=,args=`.
nonisolated struct ProcessRecord: Equatable, Sendable {
    let pid: Int32
    let ppid: Int32
    let uid: UInt32
    /// Seconds since the process started.
    let elapsed: TimeInterval
    /// `ps`'s decaying average, in percent of one core.
    let cpu: Double
    /// The full command line.
    let args: String
    /// Path of the executable: from `proc_pidpath` when Telltale can read it, otherwise guessed from `args`.
    var executable: String

    init(pid: Int32, ppid: Int32, uid: UInt32, elapsed: TimeInterval, cpu: Double, args: String, executable: String? = nil) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.elapsed = elapsed
        self.cpu = cpu
        self.args = args
        self.executable = executable ?? Self.executable(fromArgs: args)
    }

    /// The executable's file name, without a login shell's leading dash ("-zsh").
    var name: String {
        let base = (executable as NSString).lastPathComponent
        return base.hasPrefix("-") ? String(base.dropFirst()) : base
    }

    /// The command line with the executable shortened to its name: "node /a/b/vite" reads "node /a/b/vite",
    /// "/opt/homebrew/bin/redis-server *:6379" reads "redis-server *:6379".
    var shortCommand: String {
        let program = args.hasPrefix(executable) ? executable : Self.program(inArgs: args)
        let rest = args.dropFirst(program.count).trimmingCharacters(in: .whitespaces)
        let base = (program as NSString).lastPathComponent
        return rest.isEmpty ? base : "\(base) \(rest)"
    }

    /// Inside an app bundle (Spotify, Raycast's bundled node), but not Python.app inside Python.framework.
    var isInsideApp: Bool { executable.contains(".app/") && !executable.contains(".framework/") }

    /// The first word of the command line, or a longer prefix when it is a path with spaces
    /// ("/Users/jane/Library/Application Support/tool/bin/tool --flag").
    static func program(inArgs args: String) -> String {
        let words = args.split(separator: " ", omittingEmptySubsequences: false)
        guard let first = words.first.map(String.init), first.hasPrefix("/") else { return String(words.first ?? "") }
        var candidate = first
        for word in words.dropFirst() {
            if FileManager.default.fileExists(atPath: candidate) { return candidate }
            candidate += " " + word
        }
        return FileManager.default.fileExists(atPath: candidate) ? candidate : first
    }

    /// An app bundle's executable ("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless")
    /// keeps its spaces; anything else is the first word.
    static func executable(fromArgs args: String) -> String {
        if let range = args.range(of: ".app/Contents/MacOS/") {
            let tail = args[range.upperBound...]
            let end = tail.range(of: " -")?.lowerBound ?? tail.endIndex
            return String(args[..<end]).trimmingCharacters(in: .whitespaces)
        }
        return String(args.split(separator: " ", maxSplits: 1).first ?? "")
    }
}

nonisolated enum ProcessTable {
    static let arguments = ["-A", "-ww", "-o", "pid=,ppid=,uid=,etime=,%cpu=,args="]

    /// Parses `ps` output. Lines that do not have five numeric columns are skipped.
    static func parse(_ output: String) -> [ProcessRecord] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard fields.count == 6,
                  let pid = Int32(fields[0]), let ppid = Int32(fields[1]), let uid = UInt32(fields[2]),
                  let elapsed = parseElapsed(String(fields[3])),
                  let cpu = Double(fields[4].replacingOccurrences(of: ",", with: "."))
            else { return nil }
            return ProcessRecord(pid: pid, ppid: ppid, uid: uid, elapsed: elapsed, cpu: cpu,
                                 args: String(fields[5]).trimmingCharacters(in: .whitespaces))
        }
    }

    /// `etime` is `[[dd-]hh:]mm:ss`.
    static func parseElapsed(_ text: String) -> TimeInterval? {
        var days = 0.0
        var clock = Substring(text)
        if let dash = text.firstIndex(of: "-") {
            guard let d = Double(text[..<dash]) else { return nil }
            days = d
            clock = text[text.index(after: dash)...]
        }
        let parts = clock.split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let values = parts.compactMap(\.self)
        let seconds = values.reduce(0) { $0 * 60 + $1 }
        return days * 86400 + seconds
    }
}

/// Every process by pid, with parents and children, built once per refresh.
nonisolated struct ProcessTree: Sendable {
    let records: [Int32: ProcessRecord]
    let children: [Int32: [Int32]]

    init(_ list: [ProcessRecord]) {
        var records: [Int32: ProcessRecord] = [:]
        var children: [Int32: [Int32]] = [:]
        for record in list {
            records[record.pid] = record
            if record.ppid != record.pid { children[record.ppid, default: []].append(record.pid) }
        }
        self.records = records
        self.children = children
    }

    subscript(pid: Int32) -> ProcessRecord? { records[pid] }

    /// Parent first, up to (not including) launchd. Stops on a loop.
    func ancestors(of pid: Int32) -> [ProcessRecord] {
        var result: [ProcessRecord] = []
        var seen: Set<Int32> = [pid]
        var current = records[pid]?.ppid
        while let next = current, next > 1, !seen.contains(next), let record = records[next] {
            result.append(record)
            seen.insert(next)
            current = record.ppid
        }
        return result
    }

    /// Every process below `pid`, depth first.
    func descendants(of pid: Int32) -> [ProcessRecord] {
        var result: [ProcessRecord] = []
        var stack = children[pid] ?? []
        var seen: Set<Int32> = [pid]
        while let next = stack.popLast() {
            guard seen.insert(next).inserted, let record = records[next] else { continue }
            result.append(record)
            stack += children[next] ?? []
        }
        return result
    }
}
