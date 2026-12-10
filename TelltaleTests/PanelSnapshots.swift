import AppKit
import SwiftUI
import Testing
@testable import Telltale

/// Renders small pieces of the real UI as images for the landing page, the way product pages show
/// crops of settings panels. Only runs when /tmp/telltale-panels exists.
@Suite("Landing panels", .enabled(if: FileManager.default.fileExists(atPath: "/tmp/telltale-panels")))
@MainActor
struct PanelSnapshots {
    let directory = URL(fileURLWithPath: "/tmp/telltale-panels")
    private var items: [AgentItem] { DemoData.items }

    /// Renders on a transparent background with room for the panel's shadow.
    private func render(_ view: some View, width: CGFloat, name: String) throws {
        let host = NSHostingView(rootView: view.frame(width: width).padding(24).fixedSize())
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: directory.appending(path: "\(name).png"))
    }

    /// The panel look used on the page: a card like the app's own.
    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(18)
            .background(.white, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.black.opacity(0.08), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.10), radius: 14, y: 6)
            .environment(\.colorScheme, .light)
    }

    @Test func timeline() throws {
        try render(panel { DayTimeline(items: items) }, width: 640, name: "timeline")
    }

    @Test func stats() throws {
        let view = HStack(spacing: 12) {
            StatTile(value: 6, label: "Routines", symbol: "calendar", tint: .blue)
            StatTile(value: 1, label: "Running", symbol: "arrow.trianglehead.2.clockwise", tint: .teal)
            StatTile(value: 43, label: "Runs Left Today", symbol: "sun.max.fill", tint: .orange)
            StatTile(value: 1, label: "Need Attention", symbol: "exclamationmark.triangle.fill", tint: .red, emphasis: .red)
        }
        .environment(\.colorScheme, .light)
        try render(view, width: 640, name: "stats")
    }

    @Test func healthBadges() throws {
        let states: [AgentHealth] = [.ok, .running, .failing(1), .broken("x"), .off]
        try render(panel { VStack(alignment: .leading, spacing: 10) { ForEach(states, id: \.title) { StatusBadge(health: $0) } } }, width: 200, name: "badges")
    }

    @Test func routineList() throws {
        let view = panel {
            VStack(spacing: 4) {
                ForEach(items.prefix(5)) { AgentRow(item: $0, isBusy: false).padding(.horizontal, 4) }
            }
        }
        try render(view, width: 300, name: "routines")
    }

    @Test func exitCode() throws {
        let view = panel {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AgentIcon(definition: items[2].definition, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(items[2].definition.displayName).font(.headline)
                        Text(items[2].definition.label).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusBadge(health: .broken(""))
                }
                Divider()
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Exit code 78").foregroundStyle(.red).font(.callout.weight(.semibold))
                        Text(ExitCodeExplanation.explain(78)).font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
        }
        try render(view, width: 420, name: "exit-code")
    }

    @Test func glyphCatalogue() throws {
        let glyphs = RoutineGlyph.rules.map(\.glyph).prefix(18)
        let view = LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 14), count: 6), spacing: 14) {
            ForEach(Array(glyphs.enumerated()), id: \.offset) { _, glyph in
                GlyphTile(symbol: glyph.symbol, tint: glyph.hue.color, size: 56)
            }
        }
        .environment(\.colorScheme, .light)
        try render(view, width: 470, name: "glyphs")
    }

    @Test func days() throws {
        let rule = ScheduleRule(days: [1, 2, 3, 4, 5], hour: 8, minute: 0)
        let view = panel {
            VStack(alignment: .leading, spacing: 12) {
                Text(ScheduleDescription.describe(Triggers(calendar: ScheduleRules.slots(from: [rule])))).font(.headline)
                HStack(spacing: 6) {
                    ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { day in
                        let on = rule.days.contains(day)
                        Text(ScheduleDescription.weekdayInitials[day])
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .background(Circle().fill(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.tertiary)))
                    }
                }
            }
        }
        try render(view, width: 280, name: "days")
    }

    @Test func menuBar() throws {
        let store = AgentStore()
        store.setPreviewItems(items)
        let view = MenuBarView(store: store, updater: Updater(start: false))
            .background(.white, in: .rect(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 16, y: 8)
            .environment(\.colorScheme, .light)
        try render(view, width: 320, name: "menubar")
    }
}
