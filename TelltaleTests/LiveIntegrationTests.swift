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
        let store = AgentStore(activity: Self.scratchActivity())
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

    /// An activity log in a temporary folder, so live tests never add events to the user's own feed.
    static func scratchActivity() -> ActivityStore {
        ActivityStore(directory: FileManager.default.temporaryDirectory.appending(path: "telltale-live-activity-\(UUID().uuidString)"))
    }

    /// A repository of its own under the temporary folder, with a clean and a changed worktree.
    /// Remove Worktree removes the clean one, and refuses the changed one and the main one.
    @Test func removesItsOwnWorktree() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "telltale-worktrees-\(UUID().uuidString)")
        let repo = root.appending(path: "repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // Isolated from the user's git config: no signing, no hooks, no templates.
        let isolated = ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0"]
        @discardableResult
        func git(_ arguments: [String]) async throws -> ShellResult {
            let result = try await Shell.run("/usr/bin/git", ["-C", repo.path, "-c", "user.name=Telltale Test", "-c", "user.email=test@example.com",
                                                              "-c", "commit.gpgsign=false"] + arguments, environment: isolated)
            try #require(result.succeeded, "git \(arguments.joined(separator: " ")) failed: \(result.stderr)")
            return result
        }
        try await git(["init", "-q", "-b", "main"])
        try "hello\n".write(to: repo.appending(path: "README.md"), atomically: true, encoding: .utf8)
        try await git(["add", "README.md"])
        try await git(["commit", "-q", "-m", "init"])
        let cleanPath = root.appending(path: "wt-clean").path
        let dirtyPath = root.appending(path: "wt-dirty").path
        try await git(["worktree", "add", "-q", "-b", "feat/clean", cleanPath])
        try await git(["worktree", "add", "-q", "-b", "feat/dirty", dirtyPath])
        try "work in progress\n".write(toFile: dirtyPath + "/notes.txt", atomically: true, encoding: .utf8)

        let trees = await WorktreeScanner.scan(roots: [root.path])
        #expect(trees.count == 2)
        let clean = try #require(trees.first { $0.branch == "feat/clean" })
        let dirty = try #require(trees.first { $0.branch == "feat/dirty" })
        #expect(clean.isClean == true && clean.isMerged && clean.isLeftOver())
        #expect(dirty.isClean == false && dirty.changedFiles == 1 && !dirty.canRemove)

        let store = AgentStore(activity: Self.scratchActivity(), isDemo: false)
        await store.removeWorktree(clean)
        #expect(store.errorMessage == nil)
        #expect(!FileManager.default.fileExists(atPath: cleanPath))

        await #expect(throws: WorktreeError.self) { try await WorktreeScanner.remove(path: dirty.path, repository: dirty.repository) }
        #expect(FileManager.default.fileExists(atPath: dirtyPath + "/notes.txt"))
        await #expect(throws: WorktreeError.self) { try await WorktreeScanner.remove(path: repo.path, repository: repo.path) }
        #expect(FileManager.default.fileExists(atPath: repo.appending(path: "README.md").path))

        let left = try await git(["worktree", "list", "--porcelain"])
        let paths = WorktreeParser.parse(left.stdout).map { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path }
        #expect(paths.count == 2)
        #expect(!paths.contains(URL(fileURLWithPath: cleanPath).resolvingSymlinksInPath().path))
    }

    @Test func readsLoginItemsInsideTheApp() async throws {
        let items = try await BackgroundItemReader.read()
        #expect(!items.isEmpty)
    }
}
