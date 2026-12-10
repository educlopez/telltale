import SwiftUI

/// The menu bar panel: your routines at a glance, with the same feel as Control Center modules.
struct MenuBarView: View {
    let store: AgentStore
    let updater: Updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !store.myItems.isEmpty {
                DayTimeline(items: store.myItems, cron: store.cronJobs, compact: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
            if store.myItems.isEmpty {
                Text("No routines yet")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 2) {
                    ForEach(store.myItems) { item in
                        MenuRow(item: item) {
                            store.selection = item.id
                            open()
                        }
                        .contextMenu { AgentContextMenu(store: store, item: item, allowsDelete: false) }
                    }
                }
                .padding(.horizontal, 6)
            }
            if !store.unhiddenRunning.isEmpty {
                RunningNowLine(running: store.unhiddenRunning, warns: store.showsBrowserWarning) {
                    store.selection = AgentStore.runningNowID
                    open()
                }
                .padding(.horizontal, 6)
                .padding(.top, 4)
            }
            let changes = store.activityToday.count
            if changes > 0 {
                MenuLinkLine(symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90", title: "Activity",
                             subtitle: changes == 1 ? "1 change today" : "\(changes) changes today") {
                    store.selection = AgentStore.activityID
                    open()
                }
                .padding(.horizontal, 6)
            }
            if store.reclaimableKilobytes > 0 {
                MenuLinkLine(symbol: "arrow.triangle.branch", title: "Worktrees",
                             subtitle: "\(WorktreeFormat.size(store.reclaimableKilobytes)) left over") {
                    store.selection = AgentStore.worktreesID
                    open()
                }
                .padding(.horizontal, 6)
            }
            Divider().padding(.vertical, 6).padding(.horizontal, 12)
            footer
        }
        .padding(.vertical, 6)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Routines").font(.headline)
            Spacer()
            if store.attentionCount > 0 {
                Label(store.attentionCount == 1 ? "1 needs attention" : "\(store.attentionCount) need attention", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .contentTransition(.numericText())
            } else if !store.myItems.isEmpty {
                Label("All good", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .animation(.smooth, value: store.attentionCount)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            MenuAction(title: "Open Telltale", shortcut: "O") { open() }
            MenuAction(title: "Check for Updates…", shortcut: nil) { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
            MenuAction(title: "Settings…", shortcut: ",") { openSettings() }
            MenuAction(title: "Quit Telltale", shortcut: "Q") { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 6)
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate()
    }

    private func openSettings() {
        NSApp.activate()
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}

private struct MenuRow: View {
    let item: AgentItem
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AgentIcon(definition: item.definition, size: 24, emphasis: item.health.needsAttention ? .red : nil)
                Text(item.definition.displayName)
                    .lineLimit(1)
                Spacer(minLength: 12)
                TimelineView(.everyMinute) { _ in
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(item.health.needsAttention ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                StatusSymbol(health: item.health)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.primary.opacity(hovering ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var trailing: String {
        switch item.health {
        case .failing, .broken: return item.health.title
        case .running: return "Running"
        case .off: return "Off"
        default:
            return item.nextRun.map { $0.formatted(.relative(presentation: .named)) } ?? item.health.title
        }
    }
}

/// “Running now: 3 servers · 1 headless browser”, which opens the Running Now section.
private struct RunningNowLine: View {
    let running: RunningSnapshot
    let warns: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: warns ? "exclamationmark.triangle.fill" : "waveform.path.ecg")
                    .foregroundStyle(warns ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .frame(width: 24)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Running now")
                    Text(running.headline)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.interpolate)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.primary.opacity(hovering ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel(warns ? "Running now: \(running.headline). A headless browser was left running." : "Running now: \(running.headline)")
    }
}

/// A row that opens a section of the main window: a symbol, a title and one line of detail.
private struct MenuLinkLine: View {
    let symbol: String
    let title: String
    let subtitle: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.interpolate)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.primary.opacity(hovering ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityLabel("\(title): \(subtitle)")
    }
}

/// A menu-style row: text on the left, the keyboard shortcut on the right, highlighted on hover.
private struct MenuAction: View {
    let title: LocalizedStringKey
    let shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcut {
                    Text("⌘\(shortcut)")
                        .foregroundStyle(hovering ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary))
                }
            }
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(hovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .modifier(CommandShortcut(key: shortcut))
    }
}

/// Adds a Command shortcut only when the row has one.
private struct CommandShortcut: ViewModifier {
    let key: String?

    func body(content: Content) -> some View {
        if let key, let character = key.lowercased().first {
            content.keyboardShortcut(KeyEquivalent(character), modifiers: .command)
        } else {
            content
        }
    }
}
