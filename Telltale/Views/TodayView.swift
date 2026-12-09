import SwiftUI

/// The overview: how the day is going across every routine, what runs next, and what needs attention.
struct TodayView: View {
    let store: AgentStore

    private var mine: [AgentItem] { store.myItems }
    private var attention: [AgentItem] { mine.filter(\.health.needsAttention) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                stats
                card("Today") {
                    DayTimeline(items: mine, cron: store.cronJobs)
                        .padding(.top, 8)
                }
                HStack(alignment: .top, spacing: 20) {
                    card("Up Next") { upNext }
                    card("Needs Attention") { needsAttention }
                }
            }
            .padding(32)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .top) { skyWash }
        .navigationTitle("Today")
        .navigationSubtitle(Date.now.formatted(date: .complete, time: .omitted))
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .contentTransition(.interpolate)
            Text(summary)
                .font(.title3)
                .foregroundStyle(.secondary)
                .contentTransition(.interpolate)
        }
        .animation(.smooth, value: attention.count)
    }

    private var stats: some View {
        HStack(spacing: 14) {
            StatTile(value: mine.count, label: "Routines", symbol: "calendar", tint: .blue)
            StatTile(value: mine.filter { $0.health == .running }.count, label: "Running", symbol: "arrow.trianglehead.2.clockwise", tint: .teal)
            StatTile(value: TimelineRun.today(for: mine, cron: store.cronJobs).filter { $0.date >= .now }.count, label: "Runs Left Today", symbol: "sun.max.fill", tint: .orange)
            StatTile(value: attention.count, label: "Need Attention", symbol: "exclamationmark.triangle.fill", tint: attention.isEmpty ? .green : .red)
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
                            LaneIcon(lane: lane, size: 26)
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
                            AgentIcon(definition: item.definition, size: 26)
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

    private func card(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }

    /// A faint dawn gradient behind the header, the same colours as the icon.
    private var skyWash: some View {
        LinearGradient(colors: [.orange.opacity(0.14), .pink.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 320)
            .ignoresSafeArea()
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlyphTile(symbol: symbol, tint: tint, size: 30)
            Text(value, format: .number)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .contentTransition(.numericText(value: Double(value)))
                .animation(.smooth, value: value)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}
