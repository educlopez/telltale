import AppKit
import SwiftUI

extension EnvironmentValues {
    /// Tiles drawn flat and small, for dense lists like the sidebar: no gloss, no shadow.
    @Entry var tileIsFlat = false
}

/// A short time like the ones in a chat list: “now”, “12m”, “3h”, “2d”, “1w”.
enum ShortTime {
    static func between(_ date: Date, and now: Date = .now) -> String {
        let seconds = abs(date.timeIntervalSince(now))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86400: return "\(Int(seconds / 3600))h"
        case ..<(7 * 86400): return "\(Int(seconds / 86400))d"
        default: return "\(Int(seconds / (7 * 86400)))w"
        }
    }
}

/// The sidebar of the Glass window: compact rows straight on the window's backdrop, a raised glass
/// capsule for the selection, sections that fold, and the arrow keys to move between rows.
struct GlassSidebar<Footer: View>: View {
    @Bindable var store: AgentStore
    let query: String
    @ViewBuilder let footer: () -> Footer
    @AppStorage("collapsedSidebarSections") private var collapsedRaw = ""
    @FocusState private var isFocused: Bool

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    var body: some View {
        VStack(spacing: 0) {
            list
                // Rows fade out at the edges instead of being cut by a line.
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    }
                }
            footer()
        }
        .environment(\.tileIsFlat, true)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(sections) { section in sectionView(section) }
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.automatic)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(.downArrow) { move(by: 1, proxy: proxy) }
            .onKeyPress(.upArrow) { move(by: -1, proxy: proxy) }
            .overlay {
                if sections.allSatisfy({ $0.rows.isEmpty }) {
                    if !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else if store.lastRefresh != nil {
                        ContentUnavailableView("No Routines", systemImage: "sun.horizon", description: Text("Nothing in ~/Library/LaunchAgents yet."))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: SidebarSection) -> some View {
        if let title = section.title {
            SidebarSectionHeader(title: title, isCollapsed: collapsed.contains(section.id)) {
                toggle(section.id)
            }
        }
        if section.title == nil || !collapsed.contains(section.id) {
            ForEach(section.rows) { row in rowView(row) }
        }
    }

    private func rowView(_ row: SidebarRow) -> some View {
        SidebarRowView(row: row, isSelected: store.selection == row.id) {
            withAnimation(.smooth(duration: 0.25)) { store.selection = row.id }
        }
        .id(row.id)
        .contextMenu { contextMenu(for: row) }
    }

    // MARK: Rows

    private var sections: [SidebarSection] {
        var result: [SidebarSection] = []
        if query.isEmpty {
            result.append(SidebarSection(id: "top", title: nil, rows: [
                SidebarRow(id: AgentStore.todayID, title: "Today", icon: .section(.today),
                           badge: store.attentionCount, badgeIsAlert: store.attentionCount > 0),
                SidebarRow(id: AgentStore.runningNowID, title: "Running Now", icon: .section(.runningNow),
                           badge: store.runningBadgeCount, badgeIsAlert: store.runningBadgeCount > 0),
                SidebarRow(id: AgentStore.activityID, title: "Activity", icon: .section(.activity),
                           badge: store.activityToday.count),
            ]))
        }
        for group in store.groups(matching: query) {
            result.append(SidebarSection(id: "origin-\(group.origin.title)", title: group.origin.title,
                                         rows: group.items.map(routineRow)))
        }
        let cron = store.cronJobs(matching: query)
        if !cron.isEmpty {
            result.append(SidebarSection(id: "cron", title: "Cron", rows: cron.map { job in
                SidebarRow(id: job.id, title: job.displayName, icon: .cron(job),
                           detail: ScheduleDescription.describe(job.schedule),
                           meta: job.schedule.nextRuns(count: 1).first.map { ShortTime.between($0) })
            }))
        }
        let tools = store.agentTools.filter { tool in
            query.isEmpty || tool.name.localizedCaseInsensitiveContains(query)
                || tool.items.contains { $0.name.localizedCaseInsensitiveContains(query) }
        }
        if !tools.isEmpty || (query.isEmpty && store.footprintScanned) {
            var rows = tools.map { tool in
                SidebarRow(id: SectionID.agentTool(tool.id), title: tool.name, icon: .tool(tool), detail: tool.summary)
            }
            if query.isEmpty {
                rows.append(SidebarRow(id: AgentStore.worktreesID, title: "Worktrees", icon: .section(.worktrees),
                                       detail: worktreeSubtitle, badge: store.leftOverWorktrees.count))
                rows.append(SidebarRow(id: AgentStore.shellID, title: "Shell Startup", icon: .section(.shell),
                                       detail: "Lines tools added to ~/.zshrc"))
            }
            result.append(SidebarSection(id: "agents", title: "Agents", rows: rows))
        }
        if query.isEmpty {
            result.append(SidebarSection(id: "login", title: "Login Items", rows: [
                SidebarRow(id: AgentStore.loginItemsID, title: "Login & Background", icon: .section(.loginItems),
                           detail: "Apps that open at login"),
            ]))
        }
        let system = store.systemRoutines(matching: query)
        if !system.isEmpty {
            result.append(SidebarSection(id: "system", title: "System", rows: system.map { routine in
                SidebarRow(id: routine.id, title: routine.definition.displayName, icon: .definition(routine.definition),
                           detail: routine.subtitle)
            }))
        }
        return result
    }

    private func routineRow(_ item: AgentItem) -> SidebarRow {
        let health = item.health
        let detail: String
        switch health {
        case .failing, .broken: detail = health.title
        case .off: detail = "Off"
        case .running: detail = "Running"
        default: detail = ScheduleDescription.describe(item.definition.triggers)
        }
        return SidebarRow(
            id: item.id, title: item.definition.displayName, icon: .definition(item.definition),
            detail: detail, detailIsAlert: health.needsAttention,
            meta: health == .off ? nil : item.nextRun.map { ShortTime.between($0) },
            status: store.busy.contains(item.id) || health == .running ? .busy : (health.needsAttention ? .health(health) : nil),
            isDimmed: health == .off, item: item
        )
    }

    private var worktreeSubtitle: String {
        let reclaimable = store.reclaimableKilobytes
        if reclaimable > 0 { return "\(WorktreeFormat.size(reclaimable)) reclaimable" }
        let count = store.worktrees.count
        return count == 0 ? "Git worktrees in your code folders" : (count == 1 ? "1 worktree" : "\(count) worktrees")
    }

    @ViewBuilder
    private func contextMenu(for row: SidebarRow) -> some View {
        if let item = row.item {
            AgentContextMenu(store: store, item: item)
        } else if case .tool(let tool) = row.icon {
            Button("Reveal in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tool.home)])
            }
        } else if case .definition(let definition) = row.icon {
            Button("Show Plist in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([definition.plistURL])
            }
        }
    }

    // MARK: Actions

    private func toggle(_ id: String) {
        var set = collapsed
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        withAnimation(.smooth(duration: 0.25)) { collapsedRaw = set.sorted().joined(separator: ",") }
    }

    private func move(by step: Int, proxy: ScrollViewProxy) -> KeyPress.Result {
        let order = sections.flatMap { section in
            section.title != nil && collapsed.contains(section.id) ? [] : section.rows.map(\.id)
        }
        guard !order.isEmpty else { return .ignored }
        let index = store.selection.flatMap { order.firstIndex(of: $0) }
        let next = index.map { min(max($0 + step, 0), order.count - 1) } ?? 0
        store.selection = order[next]
        withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo(order[next]) }
        return .handled
    }
}

private struct SidebarSection: Identifiable {
    let id: String
    let title: String?
    let rows: [SidebarRow]
}

struct SidebarRow: Identifiable {
    enum Icon {
        case section(SectionArt)
        case definition(AgentDefinition)
        case cron(CronJob)
        case tool(AgentTool)
    }

    enum Status {
        case busy
        case health(AgentHealth)
    }

    let id: String
    let title: String
    let icon: Icon
    var detail: String? = nil
    var detailIsAlert = false
    var meta: String? = nil
    var badge = 0
    var badgeIsAlert = false
    var status: Status? = nil
    var isDimmed = false
    var item: AgentItem? = nil
}

private struct SidebarSectionHeader: View {
    let title: String
    let isCollapsed: Bool
    let toggle: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                    .opacity(isHovered || isCollapsed ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.top, 16)
            .padding(.bottom, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isHovered)
        .accessibilityLabel(Text(title))
        .accessibilityValue(isCollapsed ? Text("Collapsed") : Text("Expanded"))
        .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRowView: View {
    let row: SidebarRow
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme

    private static let iconSize: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon
                .frame(width: Self.iconSize, height: Self.iconSize)
                .padding(.top, row.detail == nil ? 0 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(isSelected || isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.68)))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    trailing
                }
                if let detail = row.detail {
                    HStack(spacing: 6) {
                        Text(detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .contentTransition(.interpolate)
                        Spacer(minLength: 4)
                        if let meta = row.meta {
                            Text(meta)
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .contentTransition(.numericText())
                        }
                    }
                    .font(.system(size: 11.5))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, row.detail == nil ? 6 : 7)
        .opacity(row.isDimmed ? 0.55 : 1)
        .background { background }
        .contentShape(.rect(cornerRadius: 12))
        .onTapGesture(perform: select)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.18), value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
    }

    @ViewBuilder
    private var icon: some View {
        SidebarGlyph(icon: row.icon, size: Self.iconSize, isProminent: isSelected || isHovered)
    }

    @ViewBuilder
    private var trailing: some View {
        if let status = row.status {
            switch status {
            case .busy: ProgressView().controlSize(.mini)
            case .health(let health):
                Image(systemName: health.symbol)
                    .font(.system(size: 11))
                    .foregroundStyle(health.color)
                    .accessibilityLabel(health.title)
            }
        } else if row.badge > 0 {
            Text(row.badge, format: .number)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(row.badge)))
        }
    }

    /// The selection is a flat grey pill; hovering only tints the row.
    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if isSelected {
            // A flat grey pill, as in Finder: it marks the row without competing with it.
            shape.fill(.primary.opacity(scheme == .dark ? 0.12 : 0.09))
        } else if isHovered {
            shape.fill(.primary.opacity(0.04))
        }
    }
}

/// A bare line glyph for the sidebar, in the text colour like Finder's: no tile and no colour.
/// Tools show their logo, everything else an outline symbol. An app keeps its real icon.
struct SidebarGlyph: View {
    let icon: SidebarRow.Icon
    let size: CGFloat
    /// Full strength on the selected or hovered row, dimmed like the title otherwise.
    var isProminent = true
    @AppStorage(IconStyle.key) private var style: IconStyle = .duotone
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if style == .mono { bare } else { tile }
    }

    /// The boxed icon of the current style, drawn flat for a dense list.
    @ViewBuilder
    private var tile: some View {
        switch icon {
        case .section(let art): SectionIcon(art: art, size: size)
        case .definition(let definition): AgentIcon(definition: definition, size: size)
        case .cron(let job): CronIcon(job: job, size: size)
        case .tool(let tool): AgentToolIcon(tool: tool, size: size)
        }
    }

    @ViewBuilder
    private var bare: some View {
        switch icon {
        case .section(let art): section(art)
        case .definition(let definition):
            if let app = definition.appBundlePath {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app)).resizable().interpolation(.high)
                    .frame(width: size, height: size)
            } else if let brand = definition.brand {
                logo(brand)
            } else {
                symbol(definition.symbol)
            }
        case .cron(let job):
            if let brand = job.brand { logo(brand) } else { symbol(job.glyph.symbol) }
        case .tool(let tool):
            if let brand = tool.brand { logo(brand) } else { symbol(tool.symbol) }
        }
    }

    private func logo(_ brand: ToolBrand) -> some View {
        Image(brand.assetName)
            .resizable()
            .renderingMode(.template)
            .aspectRatio(contentMode: .fit)
            .frame(width: size * 0.82, height: size * 0.82)
            .frame(width: size, height: size)
            .foregroundStyle(.primary.opacity(isProminent ? 0.9 : 0.62))
            .accessibilityLabel(brand.name)
    }

    private func symbol(_ name: String, _ ink: some ShapeStyle = .primary) -> some View {
        // Outline versions read lighter next to text, as in Finder.
        let outline = name.replacingOccurrences(of: ".fill", with: "")
        let resolved = NSImage(systemSymbolName: outline, accessibilityDescription: nil) == nil ? name : outline
        return Image(systemName: resolved)
            .font(.system(size: size * 0.74, weight: .regular))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.primary.opacity(isProminent ? 0.9 : 0.62))
            .frame(width: size, height: size)
    }

    @ViewBuilder
    private func section(_ art: SectionArt) -> some View {
        switch art {
        case .today:
            TimelineView(.everyMinute) { context in
                let phase = DayPhase(context.date)
                symbol(phase.symbol)
            }
        case .runningNow: symbol("waveform.path.ecg")
        case .activity: symbol("clock.arrow.trianglehead.counterclockwise.rotate.90")
        case .worktrees: symbol("arrow.triangle.branch")
        case .shell: symbol("apple.terminal")
        case .loginItems: symbol("person.badge.clock")
        case .system: symbol("gearshape.2")
        case .cron: symbol("clock")
        default: SectionIcon(art: art, size: size)
        }
    }
}
