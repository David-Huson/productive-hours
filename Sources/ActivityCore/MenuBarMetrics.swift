import Foundation

public enum MenuBarMetric: String, Codable, CaseIterable, Sendable {
    case today = "Today", week = "Week", pace = "Pace", remaining = "Remaining", activity = "Activity"
}

public enum MenuBarMetrics {
    /// Pending intervals have not been included in persisted daily totals yet.
    public static func totals(recorded: [DayTotal], pending: [Interval], settings: AppSettings) -> [DayTotal] {
        var days = Dictionary(uniqueKeysWithValues: recorded.map { ($0.id, $0) })
        for addition in Metrics.aggregate(pending, settings: settings) {
            guard var day = days[addition.id] else { days[addition.id] = addition; continue }
            day.active += addition.active; day.passive += addition.passive
            day.unproductive += addition.unproductive; day.undefined += addition.undefined
            day.ignored += addition.ignored; day.inactive += addition.inactive; day.unknown += addition.unknown
            day.scheduledEligible += addition.scheduledEligible
            day.scheduledProductive += addition.scheduledProductive
            day.scheduledUnknown += addition.scheduledUnknown
            days[day.id] = day
        }
        return days.values.sorted { $0.date < $1.date }
    }
    public static func duration(_ seconds: Double, showSeconds: Bool) -> String {
        let value = max(0, Int(seconds))
        if showSeconds { return String(format: "%d:%02d:%02d", value / 3600, value % 3600 / 60, value % 60) }
        return String(format: "%d:%02d", value / 3600, value % 3600 / 60)
    }
}
