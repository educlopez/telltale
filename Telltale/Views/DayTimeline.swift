import SwiftUI

/// One lane on today's timeline: a launchd routine or a cron job.
struct TimelineLane: Identifiable {
    enum Source {
        case routine(AgentItem)
        case cron(CronJob)
    }

    let source: Source

    var id: String {
        switch source {
        case .routine(let item): item.id
        case .cron(let job): job.id
        }
    }

    var name: String {
        switch source {
        case .routine(let item): item.definition.displayName
        case .cron(let job): job.displayName
        }
    }

    /// The routine's own colour; in the Mono icon style, neutral unless it needs attention.
    var tint: Color {
        let mono = UserDefaults.standard.string(forKey: IconStyle.key) == IconStyle.mono.rawValue
        switch source {
        case .routine(let item):
            if item.health.needsAttention { return .red }
            return mono ? .primary : (item.definition.brand.map { Color(hex: $0.hex) } ?? .gray)
        case .cron(let job): return mono ? .primary : (job.brand.map { Color(hex: $0.hex) } ?? .gray)
        }
    }

    /// Lanes for routines that are on and scheduled, then cron jobs with a time.
    static func lanes(items: [AgentItem], cron: [CronJob] = []) -> [TimelineLane] {
        items.filter { $0.health != .off && $0.definition.triggers.isScheduled }.map { TimelineLane(source: .routine($0)) }
            + cron.filter { !$0.schedule.isReboot }.map { TimelineLane(source: .cron($0)) }
    }

    func runs(now: Date = .now) -> [TimelineRun] {
        let day = Calendar.current.dateInterval(of: .day, for: now) ?? DateInterval(start: now, duration: 86400)
        let dates: [Date]
        switch source {
        case .routine(let item):
            dates = item.health == .off ? [] : item.definition.triggers.occurrences(in: day, limit: 288)
        case .cron(let job):
            dates = job.schedule.occurrences(in: day, limit: 288)
        }
        return dates.map { TimelineRun(id: "\(id)@\($0.timeIntervalSince1970)", laneID: id, name: name, tint: tint, date: $0) }
    }
}

/// One run on today's timeline.
struct TimelineRun: Identifiable, Hashable {
    let id: String
    let laneID: String
    let name: String
    let tint: Color
    let date: Date

    static func today(for lanes: [TimelineLane], now: Date = .now) -> [TimelineRun] {
        lanes.flatMap { $0.runs(now: now) }.sorted { $0.date < $1.date }
    }

    static func today(for items: [AgentItem], cron: [CronJob] = [], now: Date = .now) -> [TimelineRun] {
        today(for: TimelineLane.lanes(items: items, cron: cron), now: now)
    }

    static func == (lhs: TimelineRun, rhs: TimelineRun) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The lane's icon: the routine's own, or the cron job's tile.
struct LaneIcon: View {
    let lane: TimelineLane
    let size: CGFloat

    var body: some View {
        switch lane.source {
        case .routine(let item): SidebarGlyph(icon: .definition(item.definition), size: size)
        case .cron(let job): SidebarGlyph(icon: .cron(job), size: size)
        }
    }
}

/// Position on a 24-hour track, shared by every lane so they line up.
private func timelineX(of date: Date, in width: CGFloat) -> CGFloat {
    let start = Calendar.current.startOfDay(for: date)
    return width * min(1, max(0, date.timeIntervalSince(start) / 86400))
}

/// Today, one lane per routine: dots for set times, a fine comb for repeating routines,
/// and a sun that moves along the "now" line the way a telltale's shadow does.
struct DayTimeline: View {
    @Environment(\.appAccent) private var accent
    let items: [AgentItem]
    var cron: [CronJob] = []
    var compact = false
    /// Read so the lanes redraw when the icon style changes.
    @AppStorage(IconStyle.key) private var iconStyle: IconStyle = .duotone

    private var lanes: [TimelineLane] { TimelineLane.lanes(items: items, cron: cron) }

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
            ForEach(lanes) { lane in
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        LaneIcon(lane: lane, size: 18)
                        Text(lane.name)
                            .font(.callout)
                            .lineLimit(1)
                    }
                    .frame(width: 170, alignment: .leading)
                    Lane(lane: lane, now: now)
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
                    Sun(size: 16, now: now)
                    Rectangle()
                        .fill(LinearGradient(colors: [accent, accent.opacity(0.2)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 1)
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
        return "\(upcoming.count) more runs today. Next: \(next.name) at \(next.date.formatted(date: .omitted, time: .shortened))"
    }
}

private struct Lane: View {
    let lane: TimelineLane
    let now: Date
    @State private var hovered: Date?

    private var runs: [TimelineRun] { lane.runs(now: now) }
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
                                         with: .color(lane.tint.opacity(run.date < now ? 0.25 : 0.75)))
                        }
                    }
                } else {
                    ForEach(runs) { run in
                        let past = run.date < now
                        Circle()
                            .fill(lane.tint.opacity(past ? 0.25 : 0.85))
                            .overlay { Circle().strokeBorder(.background, lineWidth: 2) }
                            .frame(width: hovered == run.date ? 13 : 10, height: hovered == run.date ? 13 : 10)
                            .position(x: timelineX(of: run.date, in: width), y: mid)
                            .onHover { hovered = $0 ? run.date : (hovered == run.date ? nil : hovered) }
                            .help("\(lane.name), \(run.date.formatted(date: .omitted, time: .shortened))")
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
    @Environment(\.appAccent) private var accent
    let items: [TimelineLane]
    let now: Date

    var body: some View {
        let runs = TimelineRun.today(for: items.filter { $0.runs(now: now).count <= 24 }, now: now)
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.fill.tertiary).frame(height: 4)
                    Capsule()
                        .fill(accent.opacity(0.45))
                        .frame(width: max(4, timelineX(of: now, in: width)), height: 4)
                    ForEach(runs) { run in
                        Circle()
                            .fill(run.tint.opacity(run.date < now ? 0.25 : 0.85))
                            .overlay { Circle().strokeBorder(.background, lineWidth: 1) }
                            .frame(width: 7, height: 7)
                            .position(x: timelineX(of: run.date, in: width), y: proxy.size.height / 2)
                    }
                    Sun(size: 12, now: now)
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

/// The sun, or the moon at night, where "now" is: sunrise, daytime sun, sunset or moon by the hour.
private struct Sun: View {
    @Environment(\.appAccent) private var accent
    let size: CGFloat
    let now: Date

    var body: some View {
        let phase = DayPhase(now)
        Image(systemName: phase.symbol)
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(phase == .night ? .hierarchical : .monochrome)
            .foregroundStyle(LinearGradient(colors: [accent.mix(with: .white, by: 0.25), accent], startPoint: .top, endPoint: .bottom))
            .shadow(color: accent.opacity(0.45), radius: size / 4)
            .contentTransition(.symbolEffect(.replace))
            .background(Circle().fill(.background).frame(width: size + 5, height: size + 5))
            .help(phase.title)
            .accessibilityHidden(true)
    }
}
