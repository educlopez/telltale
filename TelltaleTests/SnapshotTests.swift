import AppKit
import SwiftUI
import Testing
@testable import Telltale

/// Renders views to PNG for visual review. Only runs when /tmp/telltale-snapshots exists
/// (an environment variable does not reach a test bundle hosted inside the app).
@Suite("Snapshots", .enabled(if: FileManager.default.fileExists(atPath: "/tmp/telltale-snapshots")))
@MainActor
struct SnapshotTests {
    let directory = URL(fileURLWithPath: "/tmp/telltale-snapshots")

    private func render(_ view: some View, size: CGSize, name: String) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: directory.appending(path: "\(name).png"))
    }

    @Test func scheduleEditor() throws {
        let item = DemoData.items[4]
        try render(ScheduleEditor(item: item) { _ in }, size: CGSize(width: 520, height: 560), name: "schedule-editor")
    }

    @Test func newRoutineSheet() throws {
        let sheet = NewRoutineSheet(
            takenLabels: [], logDirectory: URL(fileURLWithPath: "/Users/jane/Library/Logs/Telltale"),
            agentsDirectory: URL(fileURLWithPath: "/Users/jane/Library/LaunchAgents"),
            name: "Back Up Photos", source: .command, command: "~/bin/backup-photos.sh --quiet",
            triggers: Triggers(calendar: (1...5).map { CalendarSlot(minute: 30, hour: 7, weekday: $0) })
        ) { _ in }
        try render(sheet, size: CGSize(width: 560, height: 720), name: "new-routine")
        let empty = NewRoutineSheet(takenLabels: [], logDirectory: URL(fileURLWithPath: "/tmp"), agentsDirectory: URL(fileURLWithPath: "/tmp")) { _ in }
        try render(empty, size: CGSize(width: 560, height: 720), name: "new-routine-empty")
    }

    @Test func aiSheets() throws {
        let store = AgentStore(isDemo: true)
        let text = AIRequest(kind: .diagnose, subject: "Sync Notes", provider: "Claude Code", state: .text(DemoData.aiReply(.diagnose)))
        try render(AIResultSheet(store: store, request: text).background(.background), size: CGSize(width: 560, height: 500), name: "ai-diagnose")
        let running = AIRequest(kind: .explain, subject: "Download Invoices", provider: "Claude Code")
        try render(AIResultSheet(store: store, request: running).background(.background), size: CGSize(width: 560, height: 500), name: "ai-running")
        let suggestions = AIRequest(kind: .cleanUp, subject: nil, provider: "Codex", state: .suggestions([
            CleanupSuggestion(entryID: "routine:com.example.sync-notes", name: "Sync Notes", title: "Turn off this routine",
                              reason: "It has failed on every run this week.", selection: "com.example.sync-notes"),
            CleanupSuggestion(entryID: "worktree:~/Developer/shop-wt", name: "shop-wt", title: "Remove this worktree",
                              reason: "Its branch was merged two weeks ago.", selection: SectionID.worktrees),
        ]))
        try render(AIResultSheet(store: store, request: suggestions).background(.background), size: CGSize(width: 560, height: 500), name: "ai-clean-up")
        let sheet = NewRoutineSheet(takenLabels: [], logDirectory: URL(fileURLWithPath: "/tmp"), agentsDirectory: URL(fileURLWithPath: "/tmp"),
                                    providerTitle: "Claude Code", describe: { _ in throw AIError.cancelled }) { _ in }
        try render(sheet, size: CGSize(width: 560, height: 720), name: "new-routine-describe")
    }

    @Test func historySection() throws {
        let records = DemoData.history["com.example.download-invoices"] ?? []
        let form = Form { HistorySection(records: records) }.formStyle(.grouped)
        try render(form, size: CGSize(width: 620, height: 620), name: "history")
        let empty = Form { HistorySection(records: []) }.formStyle(.grouped)
        try render(empty, size: CGSize(width: 620, height: 260), name: "history-empty")
    }

    @Test func menuBar() throws {
        let store = AgentStore(isDemo: true)
        store.setPreviewItems(DemoData.items)
        store.setPreviewRunning(DemoData.running)
        try render(MenuBarView(store: store, updater: Updater(start: false)).background(.background), size: CGSize(width: 320, height: 500), name: "menu-bar")
    }

    @Test func runningNow() throws {
        let store = AgentStore(isDemo: true)
        store.setPreviewRunning(DemoData.running)
        try render(RunningNowView(store: store, refreshesItself: false), size: CGSize(width: 760, height: 980), name: "running-now")
        let empty = AgentStore(isDemo: true)
        try render(RunningNowView(store: empty, refreshesItself: false), size: CGSize(width: 760, height: 560), name: "running-now-empty")
    }

    /// A demo store with the sample agents, worktrees, shell files and activity loaded.
    private func footprintStore() async -> AgentStore {
        let store = AgentStore(isDemo: true)
        await store.refresh()
        return store
    }

    @Test func agents() async throws {
        let tools = DemoData.agentTools
        try render(AgentToolView(tool: tools[0]), size: CGSize(width: 760, height: 1500), name: "agents-claude")
        try render(AgentToolView(tool: tools[1]), size: CGSize(width: 760, height: 620), name: "agents-codex")
    }

    @Test func worktrees() async throws {
        let store = await footprintStore()
        try render(WorktreesView(store: store, scansItself: false), size: CGSize(width: 780, height: 900), name: "worktrees")
    }

    @Test func activity() async throws {
        let store = await footprintStore()
        try render(ActivityView(store: store), size: CGSize(width: 760, height: 1300), name: "activity")
    }

    @Test func shellStartup() async throws {
        let store = await footprintStore()
        try render(ShellStartupView(store: store), size: CGSize(width: 760, height: 900), name: "shell-startup")
    }
}
