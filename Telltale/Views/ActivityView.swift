import SwiftUI

/// What changed on the Mac's automation surface, newest first, grouped by day.
struct ActivityView: View {
    let store: AgentStore

    private var days: [(day: Date, events: [ActivityEvent])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: store.activity) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in (day, grouped[day]!.sorted { $0.date > $1.date }) }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    SectionIcon(art: .activity, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Activity")
                            .font(.title2.weight(.semibold))
                        Text(headline)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .contentTransition(.interpolate)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            if let error = store.activityError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            if store.activity.isEmpty {
                Section {
                    Text("Nothing yet. Telltale records a change the next time it notices one.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(days, id: \.day) { day in
                Section(dayTitle(day.day)) {
                    ForEach(day.events) { event in
                        ActivityRow(event: event) {
                            if let target = event.target { store.selection = target }
                        }
                    }
                }
            }
            Section {
            } footer: {
                Text("After each check, Telltale compares names and fingerprints of your routines, cron jobs, agent settings, worktrees and shell files with the last check. It never stores secret values. Login items are compared only when you show them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Activity")
        .navigationSubtitle(headline)
        .toolbar {
            if store.aiAvailable {
                ToolbarItem {
                    Button { store.cleanUp() } label: {
                        Label("Clean Up…", systemImage: "sparkles")
                    }
                    .disabled(store.aiRequest?.state == .running)
                    .help("Ask \(store.aiProviderTitle) which routines and worktrees are worth a look")
                }
            }
        }
    }

    private var headline: String {
        let today = store.activityToday.count
        if store.activity.isEmpty { return "Changes to routines, agents, worktrees and shell files." }
        return today == 0 ? "No changes today" : (today == 1 ? "1 change today" : "\(today) changes today")
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}

struct ActivityRow: View {
    let event: ActivityEvent
    let open: () -> Void

    private var tint: Color {
        switch event.change {
        case .added, .turnedOn: .green
        case .removed: .red
        case .turnedOff: .secondary
        case .changed, .scheduleChanged: .orange
        case .started: .indigo
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ActivityIcon(event: event)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: event.change.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, tint)
                        .background(Circle().fill(.background))
                        .offset(x: 4, y: 4)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(event.headline)
                        .foregroundStyle(.secondary)
                    if event.change != .started {
                        Text(event.title)
                            .fontWeight(.medium)
                            .lineLimit(1)
                    }
                }
                if let detail = event.detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !event.addedLines.isEmpty || !event.removedLines.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(event.addedLines.prefix(6).enumerated()), id: \.offset) { _, line in
                            DiffLine(sign: "+", text: line, tint: .green)
                        }
                        ForEach(Array(event.removedLines.prefix(6).enumerated()), id: \.offset) { _, line in
                            DiffLine(sign: "−", text: line, tint: .red)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 8)
            Text(event.date.formatted(date: .omitted, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            // Kept in place when hidden, so every time lines up.
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .opacity(event.target == nil ? 0 : 1)
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(event.target != nil ? .isButton : [])
        .accessibilityAction { open() }
    }
}

/// One added or removed line: a sign as well as a colour, so it reads without colour too.
private struct DiffLine: View {
    let sign: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(sign)
                .font(.callout.monospaced().weight(.bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.callout.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(tint.opacity(0.10), in: .rect(cornerRadius: 4))
        .accessibilityLabel("\(sign == "+" ? "Added" : "Removed") line: \(text)")
    }
}

/// The tool that made the change when there is one (a hook from Claude Code), otherwise what changed.
private struct ActivityIcon: View {
    let event: ActivityEvent

    var body: some View {
        if let brand = event.detail.flatMap({ ToolBrand.detect(commandLine: $0) }), brand.tier == .agent {
            BrandTile(brand: brand, size: 28)
        } else {
            NeutralTile(symbol: event.category.symbol, size: 28)
        }
    }
}
