import AppKit
import SwiftUI

/// Dev servers, headless browsers and long jobs that are still running, with who started them.
/// What a session left behind comes first.
struct RunningNowView: View {
    let store: AgentStore
    /// Off in snapshot tests, which render sample data and must not scan real processes.
    var refreshesItself = true
    /// Other Processes starts collapsed.
    @State private var showsOthers = false

    private var running: RunningSnapshot { store.visibleRunning }
    private var threshold: String { RunningFormat.age(TimeInterval(store.longJobMinutes * 60)) }

    var body: some View {
        Form {
            Section {
                header
            }
            section("Listening Ports", entries: RunningEntry.entries(running.servers), empty: "No servers are listening.",
                    footer: "Processes you own that listen on a TCP port. Processes in the same folder are grouped by project.")
            section("Headless Browsers", entries: running.browsers.map(RunningEntry.single), empty: "No headless browsers are running.",
                    footer: "Chrome started with --headless or by Playwright, Puppeteer or agent-browser. Stop ends the browser and its helpers.")
            section("Long-Running Jobs", entries: RunningEntry.entries(running.jobs), empty: "No jobs have run longer than \(threshold).",
                    footer: "Commands from a terminal or an agent running longer than \(threshold), and anything whose session has ended. Change it in Settings.")
            if !running.others.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsOthers.animation(.smooth)) {
                        ForEach(running.others) { RunningRow(store: store, item: $0) }
                    } label: {
                        LabeledContent("Other Processes") {
                            Text(running.others.count, format: .number)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                } footer: {
                    Text("Telemetry, MCP servers, language servers, editor helpers and tool daemons. They run next to your work, so they are not counted.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if store.hiddenRunningCount > 0 || store.showHiddenRunning {
                Section {
                    Toggle("Show Hidden (\(store.hiddenRunningCount))", isOn: Binding(
                        get: { store.showHiddenRunning },
                        set: { value in withAnimation(.smooth) { store.showHiddenRunning = value } }
                    ))
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Running Now")
        .navigationSubtitle(running.headline)
        .task {
            guard refreshesItself else { return }
            // Every 10 seconds while the section is on screen; the normal poll takes over when it is not.
            while !Task.isCancelled {
                await store.refreshRunningNow()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .confirmationDialog(
            "Stop “\(store.pendingStop?.title ?? "")”?",
            isPresented: Binding(get: { store.pendingStop != nil }, set: { if !$0 { store.pendingStop = nil } }),
            presenting: store.pendingStop
        ) { item in
            Button("Stop", role: .destructive) { Task { await store.stop(item) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(Self.confirmation(for: item))
        }
        .confirmationDialog(
            store.pendingGroupStop.map { "Stop \($0.stoppable.count) processes in “\($0.name)”?" } ?? "",
            isPresented: Binding(get: { store.pendingGroupStop != nil }, set: { if !$0 { store.pendingGroupStop = nil } }),
            presenting: store.pendingGroupStop
        ) { group in
            Button("Stop All", role: .destructive) { Task { await store.confirmStop(group) } }
            Button("Cancel", role: .cancel) {}
        } message: { group in
            Text(Self.confirmation(for: group))
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            SectionIcon(art: .runningNow, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("Running Now")
                    .font(.title2.weight(.semibold))
                Text(running.isEmpty ? "Nothing you started is still running." : running.headline)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentTransition(.interpolate)
            }
            Spacer()
            if !running.warnings.isEmpty {
                Label(running.warnings.count == 1 ? "1 browser left running" : "\(running.warnings.count) browsers left running",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.orange.opacity(0.14), in: .capsule)
            }
        }
        .padding(.vertical, 6)
        .animation(.smooth, value: running.headline)
    }

    private func section(_ title: LocalizedStringKey, entries: [RunningEntry], empty: String, footer: String) -> some View {
        Section {
            if entries.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                switch entry {
                case .single(let item): RunningRow(store: store, item: item)
                case .group(let group): RunningGroupRow(store: store, group: group)
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Names the process, its port and its folder, so the user knows what Stop ends.
    static func confirmation(for item: RunningItem) -> String {
        var parts = ["Telltale sends a stop signal to \(item.name) (process \(item.pid))"]
        if !item.ports.isEmpty { parts.append("listening on \(item.portsText)") }
        if let folder = RunningFormat.directory(item.directory) { parts.append("in \(folder)") }
        var text = parts.joined(separator: " ") + "."
        if item.helperCount > 0 { text += " Its \(item.helperCount) helper processes stop with it." }
        return text + " Anything it hasn’t saved is lost."
    }

    static func confirmation(for group: RunningGroup) -> String {
        let names = group.stoppable.map { item in
            item.ports.isEmpty ? "\(item.name) (process \(item.pid))" : "\(item.name) on \(item.portsText) (process \(item.pid))"
        }
        let folder = RunningFormat.directory(group.directory) ?? group.directory
        return "Telltale sends a stop signal to \(names.joined(separator: ", ")) in \(folder). Anything they haven’t saved is lost."
    }
}

/// Several processes in one project folder: the folder's name, a count, and the processes when expanded.
struct RunningGroupRow: View {
    let store: AgentStore
    let group: RunningGroup
    @State private var isExpanded = false

    private var isStopping: Bool { group.items.contains { store.stopping.contains($0.id) } }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.animation(.smooth)) {
            ForEach(group.items) { RunningRow(store: store, item: $0) }
        } label: {
            HStack(spacing: 12) {
                NeutralTile(symbol: "folder.fill", size: 32)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(group.name)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        if !group.ports.isEmpty {
                            Text(group.ports.map { ":\($0)" }.joined(separator: " "))
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(details)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .monospacedDigit()
                    if group.leftBehindCount > 0 {
                        LeftBehindChip(count: group.leftBehindCount == group.items.count ? nil : group.leftBehindCount)
                    } else if let starter = group.items.first?.starter, group.items.allSatisfy({ $0.starter == starter }) {
                        StarterChip(starter: starter)
                    }
                }
                Spacer(minLength: 8)
                if isStopping {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Stop All") { store.requestStop(group) }
                        .disabled(group.stoppable.isEmpty)
                        .help("Send a stop signal to every process in this folder")
                }
            }
            .padding(.vertical, 4)
            .contextMenu {
                Button("Reveal in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: group.directory)])
                }
            }
        }
    }

    private var details: String {
        var parts = ["\(group.items.count) processes"]
        if let folder = RunningFormat.directory(group.directory) { parts.append(folder) }
        parts.append(RunningFormat.cpu(group.cpu))
        return parts.joined(separator: " · ")
    }
}

struct RunningRow: View {
    let store: AgentStore
    let item: RunningItem

    private var isStopping: Bool { store.stopping.contains(item.id) }
    private var ignoredStop: Bool { store.ignoredStop.contains(item.id) }
    private var isHidden: Bool { store.isHidden(item) }

    var body: some View {
        HStack(spacing: 12) {
            if let brand = item.brand {
                BrandTile(brand: brand, size: 32)
            } else {
                NeutralTile(symbol: item.symbol, size: 32)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.title)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(item.command)
                    if !item.ports.isEmpty {
                        Text(item.portsText)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(details)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                HStack(spacing: 6) {
                    if item.isLeftBehind {
                        LeftBehindChip()
                    } else {
                        StarterChip(starter: item.starter)
                    }
                    if let role = item.helperRole {
                        InfoChip(title: role.title, symbol: role.symbol)
                    }
                    if item.holdsDisplaySleep {
                        WarningChip(title: "Keeps display awake", symbol: "display")
                    } else if item.needsWarning {
                        WarningChip(title: "Up over 30 min", symbol: "clock.badge.exclamationmark")
                    }
                    if isHidden {
                        InfoChip(title: "Hidden", symbol: "eye.slash")
                    }
                }
            }
            Spacer(minLength: 8)
            actions
        }
        .padding(.vertical, 4)
        .opacity(isHidden ? 0.6 : 1)
        .contextMenu { RunningItemMenu(store: store, item: item) }
        .animation(.smooth, value: isStopping)
        .animation(.smooth, value: ignoredStop)
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 6) {
            if isStopping {
                ProgressView().controlSize(.small)
            } else if ignoredStop {
                Button("Force Stop", role: .destructive) { Task { await store.stop(item, force: true) } }
                    .help("It didn’t stop within 5 seconds. Force Stop ends it at once.")
            } else {
                Button("Stop") { store.requestStop(item) }
                    .disabled(!item.canStop)
                    .help(item.canStop ? "Send a stop signal" : "Telltale only stops processes you started")
            }
            Menu {
                RunningItemMenu(store: store, item: item, includesStop: false)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .accessibilityLabel("More")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var details: String {
        var parts: [String] = []
        if item.category == .browser {
            parts.append(item.helperCount == 0 ? "1 process" : "\(item.helperCount + 1) processes")
        } else if let folder = RunningFormat.directory(item.directory) {
            parts.append(folder)
        }
        parts.append("up \(RunningFormat.age(item.elapsed))")
        parts.append(RunningFormat.cpu(item.cpu))
        return parts.joined(separator: " · ")
    }
}

/// Stop, Hide, Reveal in Finder and Copy Command.
struct RunningItemMenu: View {
    let store: AgentStore
    let item: RunningItem
    var includesStop = true

    var body: some View {
        if includesStop && item.canStop {
            Button("Stop…", systemImage: "stop.fill") { store.requestStop(item) }
            Divider()
        }
        if store.isHidden(item) {
            Button("Unhide", systemImage: "eye") { withAnimation(.smooth) { store.unhide(item) } }
        } else {
            Button("Hide", systemImage: "eye.slash") { withAnimation(.smooth) { store.hide(item) } }
                .help("Hide this and the same command in the same folder from now on")
        }
        Divider()
        Button("Reveal in Finder", systemImage: "folder") {
            if let directory = item.directory {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: directory)])
            }
        }
        .disabled(item.directory == nil)
        Button("Copy Command", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.command, forType: .string)
        }
    }
}

/// “Started by”: a small labelled capsule with the starter's symbol.
struct StarterChip: View {
    let starter: Starter

    var body: some View {
        InfoChip(title: starter.title, symbol: starter.symbol, brand: starter.brand)
            .help("Started by \(starter.title)")
            .accessibilityLabel("Started by \(starter.title)")
    }
}

/// The session that started it is gone.
struct LeftBehindChip: View {
    /// Set when only some of a group's processes were left behind.
    var count: Int?

    var body: some View {
        WarningChip(title: count.map { "\($0) left behind" } ?? "Left behind", symbol: "figure.walk.departure")
            .help("The terminal or agent session that started it has ended, so nothing will stop it")
    }
}

struct InfoChip: View {
    let title: String
    let symbol: String
    var brand: ToolBrand? = nil

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let brand {
                Image(brand.assetName).resizable().renderingMode(.template).aspectRatio(contentMode: .fit)
                    .frame(width: 11, height: 11)
            } else {
                Image(systemName: symbol)
            }
        }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.fill.tertiary, in: .capsule)
    }
}

struct WarningChip: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.orange)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.orange.opacity(0.14), in: .capsule)
    }
}

/// The sidebar's Running Now symbol: green, and the selection's own colour when the row is selected.
struct RunningNowSidebarIcon: View {
    var body: some View { SectionIcon(art: .runningNow, size: 22) }
}

extension RunningItem {
    var tint: Color {
        switch category {
        case .browser: return needsWarning ? .orange : .teal
        case .job: return .gray
        case .helper: return .gray
        case .server:
            switch kind ?? .other {
            case .vite: return .purple
            case .next: return .indigo
            case .node: return .green
            case .pythonHTTP, .python: return .blue
            case .rails, .ruby: return .red
            case .php: return .indigo
            case .postgres: return .cyan
            case .redis: return .pink
            case .docker: return .blue
            case .other: return .gray
            }
        }
    }
}
