import Darwin
import Foundation

/// Reads per-process facts straight from the kernel with libproc: no extra process to start.
nonisolated enum ProcessInfoReader {
    struct BSDInfo: Sendable, Equatable {
        let ppid: Int32
        let uid: UInt32
        let startTime: Int
        let isZombie: Bool
    }

    static func bsdInfo(_ pid: Int32) -> BSDInfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        // SZOMB: exited, waiting for its parent to collect it.
        return BSDInfo(ppid: Int32(info.pbi_ppid), uid: info.pbi_uid, startTime: Int(info.pbi_start_tvsec), isZombie: info.pbi_status == 5)
    }

    /// The process's working directory, when it belongs to the user.
    static func workingDirectory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    static func executablePath(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Telltale's parents, read live, up to launchd.
    static func ownAncestors() -> Set<Int32> {
        var result = Set<Int32>()
        var current = getppid()
        while current > 1, result.insert(current).inserted, let info = bsdInfo(current) {
            current = info.ppid
        }
        return result
    }
}

nonisolated enum ProcessScanner {
    /// One `ps` and one `lsof` per refresh; `pmset` only when a headless browser is up.
    @concurrent
    static func scan(routines: [Int32: String], longJobThreshold: TimeInterval) async -> RunningSnapshot {
        let locale = ["LC_ALL": "C"]
        async let psResult = try? Shell.run("/bin/ps", ProcessTable.arguments, timeout: .seconds(10), environment: locale)
        async let lsofResult = try? Shell.run("/usr/sbin/lsof", ListeningPorts.arguments, timeout: .seconds(10), environment: locale)
        guard let ps = await psResult, ps.succeeded else { return .empty }
        let uid = getuid()
        let records = ProcessTable.parse(ps.stdout).map { record -> ProcessRecord in
            // Only the user's own processes can be read, which are the only ones that matter here.
            guard record.uid == uid, let path = executablePath(record.pid) else { return record }
            var copy = record
            copy.executable = path
            return copy
        }
        let tree = ProcessTree(records)
        // lsof exits 1 when nothing listens; its output is still right.
        let listeners = ListeningPorts.parse(await lsofResult?.stdout ?? "")

        var displaySleep = Set<Int32>()
        if records.contains(where: { $0.uid == uid && HeadlessDetection.isAutomated($0) }),
           let pmset = try? await Shell.run("/usr/bin/pmset", ["-g", "assertions"], timeout: .seconds(5), environment: locale) {
            displaySleep = PowerAssertions.displaySleepPIDs(pmset.stdout)
        }

        return RunningNowBuilder(
            tree: tree, listeners: listeners, displaySleepPIDs: displaySleep, routines: routines,
            currentUID: uid, ownPID: getpid(), longJobThreshold: longJobThreshold,
            directory: { ProcessInfoReader.workingDirectory($0) },
            startTime: { ProcessInfoReader.bsdInfo($0)?.startTime ?? 0 }
        ).build()
    }

    private static func executablePath(_ pid: Int32) -> String? {
        ProcessInfoReader.executablePath(pid)
    }
}

nonisolated struct ProcessSignalError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Sends signals, after checking again, right before, that the process is still the one the user saw.
nonisolated enum ProcessSignaller {
    @concurrent
    static func signal(_ item: RunningItem, _ signal: Int32) async throws {
        let pid = item.pid
        guard item.canStop else { throw ProcessSignalError(message: "Telltale doesn’t stop “\(item.title)”.") }
        guard pid > 1, pid != getpid() else { throw ProcessSignalError(message: "Telltale doesn’t stop itself.") }
        guard let info = ProcessInfoReader.bsdInfo(pid), info.startTime == item.startTime else {
            throw ProcessSignalError(message: "“\(item.title)” has already stopped.")
        }
        guard info.uid == getuid(), info.uid != 0 else {
            throw ProcessSignalError(message: "“\(item.title)” belongs to another user or to macOS.")
        }
        guard !ProcessInfoReader.ownAncestors().contains(pid) else {
            throw ProcessSignalError(message: "Telltale doesn’t stop the app that opened it.")
        }
        guard kill(pid, signal) == 0 else {
            throw ProcessSignalError(message: "Couldn’t stop “\(item.title)”: \(String(cString: strerror(errno))).")
        }
    }

    /// Still the same process, and not just waiting for its parent to collect it.
    @concurrent
    static func isAlive(_ item: RunningItem) async -> Bool {
        guard let info = ProcessInfoReader.bsdInfo(item.pid) else { return false }
        return info.startTime == item.startTime && !info.isZombie
    }
}
