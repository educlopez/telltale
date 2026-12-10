import SwiftUI

/// The overview: how the day is going across every routine, what runs next, and what needs attention.
struct TodayView: View {
    let store: AgentStore
    @AppStorage(IconStyle.key) private var iconStyle: IconStyle = .duotone

    private var mine: [AgentItem] { store.myItems }
    private var attention: [AgentItem] { mine.filter(\.health.needsAttention) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
                stats
                section("Today") {
                    DayTimeline(items: mine, cron: store.cronJobs)
                        .padding(.top, 4)
                }
                HStack(alignment: .top, spacing: 16) {
                    section("Up Next") { upNext }
                    section("Needs Attention") { needsAttention }
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 32)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .top) { if iconStyle == .colour { skyWash } }
        .navigationTitle("Today")
        .navigationSubtitle(Date.now.formatted(date: .complete, time: .omitted))
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting)
                .font(.system(size: 30, weight: .semibold))
                .tracking(-0.3)
                .contentTransition(.interpolate)
            Text(summary)
                .font(.title3)
                .foregroundStyle(.secondary)
                .contentTransition(.interpolate)
        }
        .animation(.smooth, value: attention.count)
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatTile(value: mine.count, label: "Routines", symbol: "calendar", tint: .gray)
            StatTile(value: mine.filter { $0.health == .running }.count, label: "Running", symbol: "arrow.trianglehead.2.clockwise", tint: .gray)
            StatTile(value: TimelineRun.today(for: mine, cron: store.cronJobs).filter { $0.date >= .now }.count, label: "Runs Left Today", symbol: "sun.max.fill", tint: .gray)
            StatTile(value: attention.count, label: "Need Attention",
                     symbol: attention.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                     tint: attention.isEmpty ? .green : .red, emphasis: attention.isEmpty ? nil : .red)
        }
    }

    @ViewBuilder
    private var upNext: some View {
        let routines = mine.compactMap { item in item.nextRun.map { (TimelineLane(source: .routine(item)), $0) } }
        let cron = store.cronJobs.compactMap { job in job.schedule.nextRuns(count: 1).first.map { (TimelineLane(source: .cron(job)), $0) } }
        let next = (routines + cron)
            .sorted { $0.1 < $1.1 }
            .prefix(5)
        if next.isEmpty {
            Text("Nothing scheduled.")
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(next), id: \.0.id) { lane, date in
                    Button { withAnimation(.smooth) { store.selection = lane.id } } label: {
                        HStack(spacing: 10) {
                            LaneIcon(lane: lane, size: 22)
                            Text(lane.name).lineLimit(1)
                            Spacer()
                            TimelineView(.everyMinute) { _ in
                                Text(date.formatted(.relative(presentation: .named)))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.vertical, 7)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if lane.id != next.last?.0.id { Divider() }
                }
            }
        }
    }

    @ViewBuilder
    private var needsAttention: some View {
        if attention.isEmpty {
            Label("Every routine finished its last run successfully.", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .symbolEffect(.bounce, options: .nonRepeating)
        } else {
            VStack(spacing: 0) {
                ForEach(attention) { item in
                    Button { select(item) } label: {
                        HStack(spacing: 10) {
                            SidebarGlyph(icon: .definition(item.definition), size: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.definition.displayName).lineLimit(1)
                                Text(item.health.title)
                                    .font(.callout)
                                    .foregroundStyle(.red)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 7)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if item.id != attention.last?.id { Divider() }
                }
            }
        }
    }

    // MARK: Pieces

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title)
            VStack(alignment: .leading, spacing: 0) { content() }
                .card(padding: 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A faint wash of the sky at this hour behind the header.
    private var skyWash: some View {
        let sky = DayPhase().sky
        return LinearGradient(colors: [sky[0].opacity(0.12), sky[1].opacity(0.05), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 300)
            .allowsHitTesting(false)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<19: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private var summary: String {
        if mine.isEmpty { return "You don’t have any routines yet." }
        if attention.isEmpty { return "All \(mine.count) of your routines are healthy." }
        return attention.count == 1 ? "1 routine needs your attention." : "\(attention.count) routines need your attention."
    }

    private func select(_ item: AgentItem) {
        withAnimation(.smooth) { store.selection = item.id }
    }
}

struct StatTile: View {
    let value: Int
    let label: LocalizedStringKey
    let symbol: String
    let tint: Color
    var emphasis: Color? = nil
    var prefersDark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: emphasis == nil ? symbol.replacingOccurrences(of: ".fill", with: "") : symbol)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(emphasis.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                .frame(height: 22)
            Text(value, format: .number)
                .font(.system(size: 26, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(emphasis.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.primary))
                .contentTransition(.numericText(value: Double(value)))
                .animation(.smooth, value: value)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .card(padding: 14)
    }
}
