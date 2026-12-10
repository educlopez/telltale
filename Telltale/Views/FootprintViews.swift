import AppKit
import SwiftUI

/// A coding agent's icon: its app's icon when the app is installed, otherwise a tinted tile.
struct AgentToolIcon: View {
    let tool: AgentTool
    var size: CGFloat = 28

    var body: some View {
        if let brand = tool.brand {
            BrandTile(brand: brand, size: size)
        } else if let appPath = tool.appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            NeutralTile(symbol: tool.symbol, size: size)
        }
    }
}

struct AgentToolRow: View {
    let tool: AgentTool

    var body: some View {
        HStack(spacing: 10) {
            AgentToolIcon(tool: tool)
            VStack(alignment: .leading, spacing: 1) {
                Text(tool.name).lineLimit(1)
                Text(tool.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }
}

/// Everything one agent set up, grouped by kind. Read-only.
struct AgentToolView: View {
    let tool: AgentTool
    /// Kinds whose full list is showing; long lists start with the first dozen.
    @State private var expandedKinds: Set<FootprintKind> = []

    private static let preview = 12

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    AgentToolIcon(tool: tool, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tool.name)
                            .font(.title2.weight(.semibold))
                        Text(WorktreeFormat.path(tool.home))
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    ReadOnlyBadge(title: "Read-Only")
                }
                .padding(.vertical, 6)
            }
            Section("Overview") {
                ForEach(FootprintKind.allCases, id: \.self) { kind in
                    let count = tool.items(kind).count
                    if count > 0 {
                        LabeledContent {
                            Text(count, format: .number).monospacedDigit()
                        } label: {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                }
                ForEach(tool.facts, id: \.self) { fact in
                    LabeledContent(fact.label) { Text(fact.value).textSelection(.enabled) }
                }
                PathRow(title: "Folder", path: tool.home)
            }
            ForEach(FootprintKind.allCases, id: \.self) { kind in
                let items = tool.items(kind)
                if !items.isEmpty {
                    Section {
                        let shown = expandedKinds.contains(kind) ? items : Array(items.prefix(Self.preview))
                        ForEach(shown) { FootprintRow(item: $0) }
                        if items.count > Self.preview {
                            Button(expandedKinds.contains(kind) ? "Show Fewer" : "Show All \(items.count)") {
                                withAnimation(.smooth) {
                                    if expandedKinds.contains(kind) { expandedKinds.remove(kind) } else { expandedKinds.insert(kind) }
                                }
                            }
                            .buttonStyle(.link)
                        }
                    } header: {
                        Text(kind.title)
                    } footer: {
                        if let footer = footer(kind) {
                            Text(footer).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tool.name)
        .navigationSubtitle(tool.summary)
    }

    private func footer(_ kind: FootprintKind) -> String? {
        switch kind {
        case .mcpServer: "Environment variables and headers show their names only. Telltale never reads their values into the app."
        case .hook: "Hooks run a command when the agent reaches that event: before a tool runs, when a prompt is sent, when a session starts."
        case .skill where tool.id == "shared": "Installed with npx skills into ~/.agents/skills and shared by the agents that read it."
        default: nil
        }
    }
}

/// One MCP server, skill, hook or plugin, with its details when expanded.
struct FootprintRow: View {
    let item: FootprintItem
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded.animation(.smooth)) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.facts, id: \.self) { fact in
                    LabeledContent(fact.label) {
                        Text(fact.value)
                            .font(fact.label == "Command" || fact.label == "URL" ? .callout.monospaced() : .callout)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    }
                }
                if let scope = item.scope {
                    PathRow(title: "Project", path: scope)
                }
                PathRow(title: "Defined In", path: item.path)
                if let modified = item.modified {
                    LabeledContent("Modified") { Text(modified.formatted(date: .abbreviated, time: .shortened)) }
                }
                if let size = item.size {
                    LabeledContent("Size") { Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
                }
            }
            .font(.callout)
            .padding(.vertical, 4)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        if let scope = item.scope {
                            InfoChip(title: (scope as NSString).lastPathComponent, symbol: "folder")
                                .help("Only in \(WorktreeFormat.path(scope))")
                        }
                        if !item.isEnabled {
                            InfoChip(title: "Off", symbol: "pause.circle")
                        }
                    }
                    if !item.summary.isEmpty {
                        Text(item.summary)
                            .font(item.kind == .mcpServer || item.kind == .hook ? .callout.monospaced() : .callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                if let modified = item.modified {
                    Text(modified, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help(modified.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .contentShape(.rect)
            .onTapGesture { withAnimation(.smooth) { isExpanded.toggle() } }
            .contextMenu {
                Button("Reveal in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                }
                Button("Copy Name", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.name, forType: .string)
                }
                Button("Copy Path", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.path, forType: .string)
                }
            }
        }
    }
}

/// Shown while the first scan of agent configs runs, or when a tool is gone.
struct AgentToolPlaceholder: View {
    let isScanning: Bool

    var body: some View {
        if isScanning {
            ProgressView("Reading agent settings…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("Agent Not Found", systemImage: "questionmark.folder", description: Text("Its settings folder is no longer in your home folder."))
        }
    }
}
