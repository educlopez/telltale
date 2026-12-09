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

    @Test func readsLoginItemsInsideTheApp() async throws {
        let items = try await BackgroundItemReader.read()
        #expect(!items.isEmpty)
    }
}
