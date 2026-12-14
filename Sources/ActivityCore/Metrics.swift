import Foundation

public struct DayTotal: Codable, Identifiable, Sendable {
    public var id: String
    public var date: Date
    public var active = 0.0
    public var passive = 0.0
    public var unproductive = 0.0
    public var undefined = 0.0
    public var ignored = 0.0
    public var inactive = 0.0
    public var unknown = 0.0
    public var scheduledEligible = 0.0
    public var scheduledProductive = 0.0
    public var scheduledUnknown = 0.0
    public var productive: Double { active + passive }
    public var observed: Double { productive + unproductive + undefined + ignored + inactive }
    /// Totals are additive per day, so disjoint interval sets can be aggregated separately and summed.
    public mutating func add(_ other: DayTotal) {
        active += other.active; passive += other.passive; unproductive += other.unproductive
        undefined += other.undefined; ignored += other.ignored; inactive += other.inactive; unknown += other.unknown
        scheduledEligible += other.scheduledEligible; scheduledProductive += other.scheduledProductive; scheduledUnknown += other.scheduledUnknown
    }
}

public extension DayTotal {
    init(id: String, date: Date) { self.id = id; self.date = date }
}

public struct WeeklyMetrics: Sendable {
    public var start: Date
    public var end: Date
    public var days: [DayTotal]
    public var productive: Double { days.reduce(0) { $0 + $1.productive } }
    public var unknown: Double { days.reduce(0) { $0 + $1.unknown } }
    public var minimum: Double
    public var maximum: Double
    public var remainingCapacity: Double
    public var scheduledCapacity: Double
    public var elapsedScheduleFraction: Double {
        guard scheduledCapacity > 0 else { return 0 }
        return min(1, max(0, 1 - remainingCapacity / scheduledCapacity))
    }
    public var expectedMinimum: Double { minimum * elapsedScheduleFraction }
    public var expectedMaximum: Double { maximum * elapsedScheduleFraction }
    public var projection: Double?
    public var projectionLow: Double?
    public var projectionHigh: Double?
    public var usableDays: Int
    public var remaining: Double { max(0, minimum - productive) }
    public var headroom: Double { max(0, maximum - productive) }
    public var overage: Double { max(0, productive - maximum) }
    public var status: String {
        guard scheduledCapacity > 0 else { return "Set work schedule" }
        if remainingCapacity == 0 { return productive < minimum ? "Below target" : (productive > maximum ? "Above target" : "Target met") }
        if productive > maximum { return "Above target" }
        if productive >= minimum { return "Minimum met" }
        if elapsedScheduleFraction == 0 && productive == 0 { return "Schedule not started" }
        // One minute absorbs checkpoint latency, not missing work or forecast uncertainty.
        if productive + 60 < expectedMinimum { return "Behind pace" }
        if productive > expectedMaximum + 60 { return "Above pace" }
        return "On track"
    }
}

public enum Metrics {
    public struct BurnupPoint: Identifiable, Sendable {
        public var date: Date
        public var seconds: Double
        public var id: Date { date }
    }
    /// The target pace advances only during scheduled work. Actual values are daily
    /// cumulative observations; never draw unobserved future actuals.
    public static func burnup(week: WeeklyMetrics, now: Date, settings: AppSettings) -> (planned: [BurnupPoint], actual: [BurnupPoint]) {
        var planned = [BurnupPoint(date: week.start, seconds: 0)]
        var actual: [BurnupPoint] = now >= week.start ? [.init(date: week.start, seconds: 0)] : []
        var scheduled = 0.0, logged = 0.0
        let calendar = settings.calendar
        for day in week.days {
            if let work = schedule(on: day.date, calendar: calendar, settings: settings), week.scheduledCapacity > 0 {
                planned.append(.init(date: work.start, seconds: week.maximum * scheduled / week.scheduledCapacity))
                scheduled += work.duration
                planned.append(.init(date: work.end, seconds: week.maximum * scheduled / week.scheduledCapacity))
            }
            guard day.date < now else { continue }
            logged += day.productive
            let end = calendar.date(byAdding: .day, value: 1, to: day.date)!
            actual.append(.init(date: min(end, now), seconds: logged))
        }
        if planned.last?.date != week.end {
            planned.append(.init(date: week.end, seconds: planned.last?.seconds ?? 0))
        }
        // Adjacent full-day shifts can share a boundary; keep chart IDs unique.
        var uniquePlan: [BurnupPoint] = []
        for point in planned {
            if uniquePlan.last?.date == point.date { uniquePlan[uniquePlan.count - 1] = point }
            else { uniquePlan.append(point) }
        }
        return (uniquePlan, actual)
    }

    public static func dayLabel(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE MMM d yyyy")
        return formatter.string(from: date)
    }
    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }
    public static func schedule(on day: Date, settings: AppSettings) -> DateInterval? {
        schedule(on: day, calendar: settings.calendar, settings: settings)
    }
    /// `settings.calendar` builds a new Calendar and TimeZone on every access; hot paths pass one in.
    static func schedule(on day: Date, calendar c: Calendar, settings: AppSettings) -> DateInterval? {
        guard settings.workdays.contains(c.component(.weekday, from: day)) else { return nil }
        let midnight = c.startOfDay(for: day)
        guard let start = c.date(bySettingHour: settings.startHour, minute: 0, second: 0, of: midnight),
              let end = settings.endHour == 24 ? c.date(byAdding: .day, value: 1, to: midnight) : c.date(bySettingHour: settings.endHour, minute: 0, second: 0, of: midnight), end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
    public static func aggregate(_ intervals: [Interval], settings: AppSettings) -> [DayTotal] {
        let c = settings.calendar
        var totals: [String: DayTotal] = [:]
        // Intervals arrive mostly in time order, so calendar work is done once per day, not per slice.
        struct DayContext { let start: Date; let next: Date; let dst: Date?; let key: String; let schedule: DateInterval? }
        var context: DayContext?
        for interval in intervals where interval.end > interval.start {
            var cursor = Date(epochMS: interval.start)
            let finish = Date(epochMS: interval.end)
            while cursor < finish {
                if context.map({ cursor < $0.start || cursor >= $0.next }) ?? true {
                    let day = c.startOfDay(for: cursor)
                    let next = c.date(byAdding: .day, value: 1, to: day)!
                    context = DayContext(start: day, next: next, dst: c.timeZone.nextDaylightSavingTimeTransition(after: day),
                                         key: dayKey(day, calendar: c), schedule: schedule(on: day, calendar: c, settings: settings))
                }
                let today = context!
                let day = today.start, next = today.next, key = today.key
                // Explicitly split at DST transitions as well as local midnight. A day holds at most one
                // transition, so once the cursor passes it the next one lies beyond this day.
                let dst = today.dst.flatMap { $0 > cursor ? $0 : nil }
                let end = min(finish, next, dst ?? next)
                let seconds = end.timeIntervalSince(cursor)
                var total = totals[key] ?? DayTotal(id: key, date: day)
                let productivity: ProductivityClass = interval.source.privateBrowsing ? .ignored : interval.source.productivity
                switch interval.activity {
                case .unknown: total.unknown += seconds
                case .inactive: total.inactive += seconds
                case .active, .passive:
                    switch productivity {
                    case .productive:
                        if interval.activity == .active { total.active += seconds } else { total.passive += seconds }
                    case .unproductive: total.unproductive += seconds
                    case .undefined: total.undefined += seconds
                    case .ignored: total.ignored += seconds
                    }
                }
                if let schedule = today.schedule {
                    let eligible = max(0, min(end, schedule.end).timeIntervalSince(max(cursor, schedule.start)))
                    if interval.activity == .unknown { total.scheduledUnknown += eligible }
                    else if productivity != .ignored || interval.activity == .inactive {
                        total.scheduledEligible += eligible
                        if interval.productive { total.scheduledProductive += eligible }
                    }
                }
                totals[key] = total; cursor = end
            }
        }
        return totals.values.sorted { $0.date < $1.date }
    }
    public static func week(containing date: Date, now: Date, totals: [DayTotal], settings: AppSettings) -> WeeklyMetrics {
        let c = settings.calendar
        let bounds = c.dateInterval(of: .weekOfYear, for: date)!
        var days: [DayTotal] = []
        var capacity = 0.0
        var scheduledCapacity = 0.0
        for offset in 0..<7 {
            let day = c.date(byAdding: .day, value: offset, to: bounds.start)!
            let key = dayKey(day, calendar: c)
            days.append(totals.first { $0.id == key } ?? DayTotal(id: key, date: day))
            if let schedule = schedule(on: day, calendar: c, settings: settings) {
                scheduledCapacity += schedule.duration
                capacity += max(0, schedule.end.timeIntervalSince(max(now, schedule.start)))
            }
        }
        let lookback = c.date(byAdding: .day, value: -28, to: now)!
        let usable = totals.filter { $0.date >= lookback && $0.date <= now && $0.scheduledEligible >= 1800 && $0.scheduledUnknown / max(1, $0.scheduledEligible + $0.scheduledUnknown) <= 0.1 }
        var denominator = 0.0, numerator = 0.0
        var yields: [Double] = []
        for day in usable {
            let weight = pow(0.9, max(0, now.timeIntervalSince(day.date) / 86400))
            denominator += day.scheduledEligible * weight
            numerator += day.scheduledProductive * weight
            yields.append(day.scheduledProductive / day.scheduledEligible)
        }
        let productive = days.reduce(0) { $0 + $1.productive }
        let unknown = days.reduce(0) { $0 + $1.scheduledUnknown }
        let eligible = days.reduce(0) { $0 + $1.scheduledEligible }
        let confident = usable.count >= 3 && unknown / max(1, unknown + eligible) <= 0.1
        let yield = min(1, max(0, numerator / max(1, denominator)))
        return WeeklyMetrics(start: bounds.start, end: bounds.end, days: days,
            minimum: settings.minimumHours * 3600, maximum: settings.maximumHours * 3600,
            remainingCapacity: capacity, scheduledCapacity: scheduledCapacity, projection: confident ? productive + capacity * yield : nil,
            projectionLow: confident ? productive + capacity * (yields.min() ?? yield) : nil,
            projectionHigh: confident ? productive + capacity * (yields.max() ?? yield) : nil, usableDays: usable.count)
    }
    public static func duration(_ seconds: Double) -> String {
        let minutes = Int(max(0, seconds) / 60)
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}
