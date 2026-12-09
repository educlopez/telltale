import SwiftUI

/// One routine run on today's timeline.
struct TimelineRun: Identifiable, Hashable {
    let id: String
    let item: AgentItem
    let date: Date

    static func today(for items: [AgentItem], now: Date = .now) -> [TimelineRun] {
        items.flatMap { runs(for: $0, now: now) }.sorted { $0.date < $1.date }
    }

    static func runs(for item: AgentItem, now: Date = .now) -> [TimelineRun] {
        guard item.health != .off else { return [] }
        let day = Calendar.current.dateInterval(of: .day, for: now) ?? DateInterval(start: now, duration: 86400)
        return item.definition.triggers.occurrences(in: day, limit: 288).map {
            TimelineRun(id: "\(item.id)@\($0.timeIntervalSince1970)", item: item, date: $0)
        }
    }

    static func == (lhs: TimelineRun, rhs: TimelineRun) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Position on a 24-hour track, shared by every lane so they line up.
private func timelineX(of date: Date, in width: CGFloat) -> CGFloat {
    let start = Calendar.current.startOfDay(for: date)
    return width * min(1, max(0, date.timeIntervalSince(start) / 86400))
}

/// Today, one lane per routine: dots for set times, a fine comb for repeating routines,
/// and a sun that moves along the "now" line the way a telltale's shadow does.
struct DayTimeline: View {
    let items: [AgentItem]
    var compact = false

    private var lanes: [AgentItem] {
        items.filter { $0.health != .off && $0.definition.triggers.isScheduled }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            if compact {
                CompactTrack(items: lanes, now: context.date)
            } else {
                full(now: context.date)
            }
        }
    }

    private func full(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lanes) { item in
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        AgentIcon(definition: item.definition, size: 18)
                        Text(item.definition.displayName)
                            .font(.callout)
                            .lineLimit(1)
                    }
                    .frame(width: 170, alignment: .leading)
                    Lane(item: item, now: now)
                        .frame(height: 28)
                }
            }
            HStack(spacing: 12) {
                Color.clear.frame(width: 170, height: 1)
                HourAxis()
            }
            .padding(.top, 6)
        }
        .overlay(alignment: .topLeading) {
            // The "now" line across every lane, offset past the label column.
            GeometryReader { proxy in
                let x = 182 + timelineX(of: now, in: proxy.size.width - 182)
                VStack(spacing: 0) {
                    Sun(size: 16)
                    Rectangle()
                        .fill(LinearGradient(colors: [.orange, .pink.opacity(0.4)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 1.5)
                }
                .frame(height: proxy.size.height + 8)
                .position(x: x, y: proxy.size.height / 2 - 4)
                .animation(.smooth(duration: 0.8), value: now)
            }
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(now: now))
    }

    private func summary(now: Date) -> String {
        let upcoming = TimelineRun.today(for: lanes, now: now).filter { $0.date >= now }
        guard let next = upcoming.first else { return "No more runs today" }
        return "\(upcoming.count) more runs today. Next: \(next.item.definition.displayName) at \(next.date.formatted(date: .omitted, time: .shortened))"
    }
}

private struct Lane: View {
    let item: AgentItem
    let now: Date
    @State private var hovered: Date?

    private var runs: [TimelineRun] { TimelineRun.runs(for: item, now: now) }
    private var isDense: Bool { runs.count > 24 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let mid = proxy.size.height / 2
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.fill.quaternary)
                    .frame(height: 4)
                    .position(x: width / 2, y: mid)
                if isDense {
                    // Repeating routines: a comb of thin ticks, faded where the day has passed.
                    Canvas { context, size in
                        for run in runs {
                            let x = timelineX(of: run.date, in: size.width)
                            let rect = CGRect(x: x - 0.75, y: size.height / 2 - 6, width: 1.5, height: 12)
                            context.fill(Path(roundedRect: rect, cornerRadius: 0.75),
                                         with: .color(item.definition.tint.opacity(run.date < now ? 0.3 : 0.8)))
                        }
                    }
                } else {
                    ForEach(runs) { run in
                        let past = run.date < now
                        Circle()
                            .fill(item.definition.tint.opacity(past ? 0.4 : 1))
                            .overlay { Circle().strokeBorder(.background, lineWidth: 2) }
                            .frame(width: hovered == run.date ? 14 : 11, height: hovered == run.date ? 14 : 11)
                            .shadow(color: past ? .clear : item.definition.tint.opacity(0.4), radius: 3)
                            .position(x: timelineX(of: run.date, in: width), y: mid)
                            .onHover { hovered = $0 ? run.date : (hovered == run.date ? nil : hovered) }
                            .help("\(item.definition.displayName), \(run.date.formatted(date: .omitted, time: .shortened))")
                    }
                }
            }
            .animation(.snappy(duration: 0.18), value: hovered)
        }
    }
}

/// Hour labels under the lanes: every six hours, with faint guides.
private struct HourAxis: View {
    var body: some View {
        GeometryReader { proxy in
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                let date = Calendar.current.date(from: DateComponents(hour: hour)) ?? .now
                Text(date.formatted(.dateTime.hour(.defaultDigits(amPM: .narrow))))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .position(x: proxy.size.width * CGFloat(hour) / 24 + 8, y: 6)
            }
        }
        .frame(height: 12)
    }
}

/// The single-track version for the menu bar: set times only, so it never gets crowded.
private struct CompactTrack: View {
    let items: [AgentItem]
    let now: Date

    var body: some View {
        let runs = TimelineRun.today(for: items.filter { TimelineRun.runs(for: $0, now: now).count <= 24 }, now: now)
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.fill.tertiary).frame(height: 4)
                    Capsule()
                        .fill(LinearGradient(colors: [.orange.opacity(0.4), .pink.opacity(0.6)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, timelineX(of: now, in: width)), height: 4)
                    ForEach(runs) { run in
                        Circle()
                            .fill(run.item.definition.tint.opacity(run.date < now ? 0.4 : 1))
                            .overlay { Circle().strokeBorder(.background, lineWidth: 1) }
                            .frame(width: 7, height: 7)
                            .position(x: timelineX(of: run.date, in: width), y: proxy.size.height / 2)
                    }
                    Sun(size: 12)
                        .position(x: timelineX(of: now, in: width), y: proxy.size.height / 2)
                }
            }
            .frame(height: 18)
            HourAxis()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today’s runs")
    }
}

private struct Sun: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "sun.max.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.orange.gradient)
            .shadow(color: .orange.opacity(0.5), radius: size / 3)
            .background(Circle().fill(.background).frame(width: size + 4, height: size + 4))
            .accessibilityHidden(true)
    }
}
