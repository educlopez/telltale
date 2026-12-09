import Foundation
import Testing
@testable import Telltale

/// Runs the real create, run and delete path against launchd with a throwaway routine, and reads
/// login items from inside the app process. Only runs when /tmp/telltale-live exists, so normal
/// test runs never touch the user's LaunchAgents folder.
@Suite("Live integration", .enabled(if: FileManager.default.fileExists(atPath: "/tmp/telltale-live")), .serialized)
@MainActor
struct LiveIntegrationTests {
    @Test func createRunAndDeleteRoutine() async throws {
        let label = "com.telltale.selftest.echo"
        let store = AgentStore()
        await store.refresh()
        #expect(!store.items.contains { $0.id == label })

        let draft = RoutineDraft(name: "Telltale self test", label: label,
                                 action: .command("echo telltale-selftest"),
                                 triggers: Triggers(calendar: [CalendarSlot(minute: 0, hour: 3)]))
        let created = await store.createRoutine(draft)
        #expect(created, "create failed: \(store.errorMessage ?? "")")

        let item = try #require(store.items.first { $0.id == label })
        #expect(item.definition.origin == .script)
        #expect(store.canDelete(item))

        await store.runNow(item)
        try await Task.sleep(for: .seconds(3))
        await store.refresh()
        let after = try #require(store.items.first { $0.id == label })
        #expect(after.status.runs ?? 0 >= 1)
        #expect(after.status.lastExitCode == 0)
        let log = try String(contentsOfFile: try #require(after.definition.logPaths.first), encoding: .utf8)
        #expect(log.contains("telltale-selftest"))

        await store.deleteRoutine(after)
        await store.refresh()
        #expect(!store.items.contains { $0.id == label })
        let plist = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents/\(label).plist")
        #expect(!FileManager.default.fileExists(atPath: plist.path))
    }

    /// Starts its own `python3 -m http.server` on a free port, finds it in Running Now with the right kind
    /// and folder, stops it through the store and checks the port is free. Signals only that process.
    @Test func stopsItsOwnServerFromRunningNow() async throws {
        func isListening(_ port: Int) async -> Bool {
            let result = try? await Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"])
            return !(result?.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
        var port = 0
        for candidate in (18_700...18_799).shuffled() where await !isListening(candidate) {
            port = candidate
            break
        }
        try #require(port != 0, "no free port")

        let folder = FileManager.default.temporaryDirectory.appending(path: "telltale-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = ["-m", "http.server", "\(port)", "--bind", "127.0.0.1"]
        server.currentDirectoryURL = folder
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        // Only this test's own process, if anything went wrong before Stop.
        defer { if server.isRunning { server.terminate() } }

        let store = AgentStore(isDemo: false)
        var found: RunningItem?
        for _ in 0..<40 where found == nil {
            try await Task.sleep(for: .milliseconds(250))
            await store.refreshRunningNow()
            found = store.running.servers.first { $0.ports.contains(port) }
        }
        let item = try #require(found, "the server never showed up in Running Now")
        #expect(item.kind == .pythonHTTP)
        let directory = try #require(item.directory)
        #expect(URL(fileURLWithPath: directory).resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
        #expect(item.canStop)

        // Never signal anything but the process this test started (or the python it runs under it).
        let parent = ProcessInfoReader.bsdInfo(item.pid)?.ppid
        try #require(item.pid == server.processIdentifier || parent == server.processIdentifier, "listener is not this test's process")

        await store.stop(item)
        #expect(store.errorMessage == nil)
        #expect(!store.ignoredStop.contains(item.id))
        #expect(await !isListening(port))
        #expect(!store.running.servers.contains { $0.ports.contains(port) })
    }

    /// A shell of its own that ignores SIGTERM: Stop waits 5 seconds and offers Force Stop, which ends it.
    @Test func offersForceStopWhenStopIsIgnored() async throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "trap '' TERM; while :; do sleep 1; done"]
        try shell.run()
        defer { if shell.isRunning { kill(shell.processIdentifier, SIGKILL) } }
        try await Task.sleep(for: .milliseconds(300))

        let pid = shell.processIdentifier
        let info = try #require(ProcessInfoReader.bsdInfo(pid))
        let item = RunningItem(category: .job, pid: pid, startTime: info.startTime, name: "sh", command: "sh -c …",
                               executable: "/bin/sh", directory: nil, elapsed: 1, cpu: 0, starter: .unknown, canStop: true)
        let store = AgentStore(isDemo: false)
        await store.stop(item)
        #expect(store.ignoredStop.contains(item.id))
        #expect(await ProcessSignaller.isAlive(item))

        await store.stop(item, force: true)
        #expect(!store.ignoredStop.contains(item.id))
        #expect(await !ProcessSignaller.isAlive(item))
    }

    @Test func readsLoginItemsInsideTheApp() async throws {
        let items = try await BackgroundItemReader.read()
        #expect(!items.isEmpty)
    }
}
