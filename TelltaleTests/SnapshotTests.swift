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

    @Test func menuBar() throws {
        let store = AgentStore()
        store.setPreviewItems(DemoData.items)
        try render(MenuBarView(store: store, updater: Updater(start: false)).background(.background), size: CGSize(width: 320, height: 450), name: "menu-bar")
    }
}
