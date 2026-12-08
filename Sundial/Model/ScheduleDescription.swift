import Foundation

/// Turns launchd triggers into short phrases: "Weekdays at 8:00 AM".
nonisolated enum ScheduleDescription {
    /// Indexed by launchd weekday (0 = Sunday).
    static var weekdayNames: [String] { Calendar.current.weekdaySymbols }
    static var weekdayInitials: [String] { Calendar.current.veryShortStandaloneWeekdaySymbols }
    static var weekdayPlural: [String] { ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"] }

    static func describe(_ triggers: Triggers) -> String {
        var parts: [String] = []
        if !triggers.calendar.isEmpty { parts.append(describe(triggers.calendar)) }
        if let interval = triggers.interval { parts.append(describe(interval: interval)) }
        if triggers.keepAlive { parts.append("Always running") }
        if !triggers.watchPaths.isEmpty { parts.append(triggers.watchPaths.count == 1 ? "When a file changes" : "When \(triggers.watchPaths.count) files change") }
        if triggers.runAtLoad { parts.append(parts.isEmpty ? "At login only" : "and at login") }
        return parts.isEmpty ? "No schedule" : parts.joined(separator: ", ")
    }

    static func describe(interval seconds: Int) -> String {
        switch seconds {
        case ..<60: "Every \(seconds) seconds"
        case 60: "Every minute"
        case ..<3600 where seconds % 60 == 0: "Every \(seconds / 60) minutes"
        case 3600: "Every hour"
        case 86400: "Every day"
        case _ where seconds % 86400 == 0: "Every \(seconds / 86400) days"
        case _ where seconds % 3600 == 0: "Every \(seconds / 3600) hours"
        default: "Every \(seconds / 60) minutes"
        }
    }

    static func describe(_ slots: [CalendarSlot]) -> String {
        // Weekday slots that share one time collapse into a range: "Weekdays at 8:00 AM".
        if slots.allSatisfy({ $0.weekday != nil && $0.day == nil && $0.month == nil && $0.hour != nil }) {
            let times = Set(slots.map(time))
            if times.count == 1, let time = times.first {
                return "\(days(Set(slots.compactMap(\.weekday)))) at \(time)"
            }
        }
        var groups: [String: [String]] = [:]
        var order: [String] = []
        for slot in slots {
            let day = dayPhrase(slot)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(time(slot))
        }
        return order.map { "\($0) at \(list(groups[$0] ?? []))" }.joined(separator: "; ")
    }

    static func days(_ days: Set<Int>) -> String {
        if days == [1, 2, 3, 4, 5] { return "Weekdays" }
        if days == [0, 6] { return "Weekends" }
        if days.count == 7 { return "Every day" }
        let ordered = days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }
        return list(ordered.map { weekdayPlural[$0] })
    }

    static func list(_ items: [String]) -> String {
        ListFormatter.localizedString(byJoining: items)
    }

    static func time(_ slot: CalendarSlot) -> String {
        guard let hour = slot.hour else {
            if let minute = slot.minute { return "minute \(minute) of every hour" }
            return "every minute"
        }
        let date = Calendar.current.date(from: DateComponents(hour: hour, minute: slot.minute ?? 0)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private static func dayPhrase(_ slot: CalendarSlot) -> String {
        if let weekday = slot.weekday { return weekdayPlural[weekday] }
        if let day = slot.day {
            if let month = slot.month {
                return "\(Calendar.current.monthSymbols[(month - 1).clamped(to: 0...11)]) \(day)"
            }
            return "Day \(day) of every month"
        }
        return "Every day"
    }
}

nonisolated extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

nonisolated extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
