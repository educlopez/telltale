import Foundation

/// One `StartCalendarInterval` entry. A nil field is a wildcard, as in launchd.
nonisolated struct CalendarSlot: Hashable, Sendable, Identifiable {
    var id = UUID()
    var minute: Int?
    var hour: Int?
    var day: Int?
    /// launchd weekday: 0 and 7 are Sunday, 1 is Monday.
    var weekday: Int?
    var month: Int?

    init(minute: Int? = nil, hour: Int? = nil, day: Int? = nil, weekday: Int? = nil, month: Int? = nil) {
        self.minute = minute
        self.hour = hour
        self.day = day
        self.weekday = weekday.map { $0 == 7 ? 0 : $0 }
        self.month = month
    }

    init(plist: [String: Any]) {
        self.init(
            minute: plist["Minute"] as? Int,
            hour: plist["Hour"] as? Int,
            day: plist["Day"] as? Int,
            weekday: plist["Weekday"] as? Int,
            month: plist["Month"] as? Int
        )
    }

    var plistValue: [String: Int] {
        var dict: [String: Int] = [:]
        if let minute { dict["Minute"] = minute }
        if let hour { dict["Hour"] = hour }
        if let day { dict["Day"] = day }
        if let weekday { dict["Weekday"] = weekday }
        if let month { dict["Month"] = month }
        return dict
    }

    /// Foundation counts weekdays from 1 (Sunday); launchd from 0 (Sunday).
    var dateComponents: DateComponents {
        var components = DateComponents()
        components.minute = minute
        components.hour = hour
        components.day = day
        components.weekday = weekday.map { $0 + 1 }
        components.month = month
        if minute == nil, hour != nil { components.minute = 0 }
        return components
    }

    static func == (lhs: CalendarSlot, rhs: CalendarSlot) -> Bool {
        lhs.plistValue == rhs.plistValue
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(plistValue)
    }
}

/// Everything that can make launchd start a job.
nonisolated struct Triggers: Equatable, Sendable {
    var calendar: [CalendarSlot] = []
    var interval: Int?
    var runAtLoad = false
    var keepAlive = false
    var watchPaths: [String] = []

    init(calendar: [CalendarSlot] = [], interval: Int? = nil, runAtLoad: Bool = false, keepAlive: Bool = false, watchPaths: [String] = []) {
        self.calendar = calendar
        self.interval = interval
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.watchPaths = watchPaths
    }

    init(plist: [String: Any]) {
        if let one = plist["StartCalendarInterval"] as? [String: Any] {
            calendar = [CalendarSlot(plist: one)]
        } else if let many = plist["StartCalendarInterval"] as? [[String: Any]] {
            calendar = many.map(CalendarSlot.init(plist:))
        }
        interval = plist["StartInterval"] as? Int
        runAtLoad = plist["RunAtLoad"] as? Bool ?? false
        if let keep = plist["KeepAlive"] as? Bool {
            keepAlive = keep
        } else {
            keepAlive = plist["KeepAlive"] is [String: Any]
        }
        watchPaths = plist["WatchPaths"] as? [String] ?? []
    }

    var isScheduled: Bool { !calendar.isEmpty || interval != nil }

    /// Every scheduled fire date inside `interval`, capped so a per-minute schedule stays cheap.
    /// Interval schedules count from the start of the window: launchd counts from load time, so they are approximate.
    func occurrences(in window: DateInterval, limit: Int = 288, calendar cal: Calendar = .current) -> [Date] {
        var dates: [Date] = []
        for slot in calendar {
            var cursor = window.start.addingTimeInterval(-1)
            while dates.count < limit,
                  let next = cal.nextDate(after: cursor, matching: slot.dateComponents, matchingPolicy: .nextTime),
                  next <= window.end {
                dates.append(next)
                cursor = next
            }
        }
        if let interval, interval >= 60 {
            var next = window.start
            while next <= window.end, dates.count < limit {
                dates.append(next)
                next = next.addingTimeInterval(TimeInterval(interval))
            }
        }
        return Array(Set(dates)).sorted()
    }

    /// Next `count` fire dates from calendar slots and the interval.
    func nextRuns(after date: Date = .now, count: Int = 3, calendar cal: Calendar = .current) -> [Date] {
        var dates: [Date] = []
        for slot in calendar {
            var cursor = date
            for _ in 0..<count {
                guard let next = cal.nextDate(after: cursor, matching: slot.dateComponents, matchingPolicy: .nextTime) else { break }
                dates.append(next)
                cursor = next
            }
        }
        if let interval, interval > 0 {
            for step in 1...count {
                dates.append(date.addingTimeInterval(TimeInterval(interval * step)))
            }
        }
        return Array(Set(dates)).sorted().prefix(count).map { $0 }
    }
}
