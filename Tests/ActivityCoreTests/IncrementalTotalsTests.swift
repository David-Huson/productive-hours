import Foundation
import Testing
@testable import ActivityCore

@Test func incrementalDayTotalsMatchFullAggregation() throws {
    var settings = AppSettings(); settings.timezone = "America/New_York"
    let calendar = settings.calendar
    // Rows span midnight and a DST transition so splitting is exercised.
    let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0))!.epochMS - 3 * 3_600_000
    let kinds: [(ProductivityClass, ActivityState)] = [(.productive, .active), (.productive, .passive), (.unproductive, .active), (.undefined, .passive), (.ignored, .active), (.productive, .inactive), (.productive, .unknown)]
    var rows: [Interval] = []
    var cursor = start
    for index in 0..<400 {
        let length = Int64(60_000 + (index * 7_919) % 900_000)
        let (productivity, activity) = kinds[index % kinds.count]
        rows.append(Interval(start: cursor, end: cursor + length, source: Source(app: "app\(index % 3)", productivity: productivity), activity: activity))
        cursor += length
    }
    let full = Dictionary(uniqueKeysWithValues: Metrics.aggregate(rows, settings: settings).map { ($0.id, $0) })
    var incremental: [String: DayTotal] = [:]
    for chunk in stride(from: 0, to: rows.count, by: 37).map({ Array(rows[$0..<min($0 + 37, rows.count)]) }) {
        for day in Metrics.aggregate(chunk, settings: settings) { incremental[day.id, default: DayTotal(id: day.id, date: day.date)].add(day) }
    }
    #expect(Set(full.keys) == Set(incremental.keys))
    for (key, expected) in full {
        let actual = try #require(incremental[key])
        let pairs: [(Double, Double)] = [(expected.active, actual.active), (expected.passive, actual.passive), (expected.unproductive, actual.unproductive),
            (expected.undefined, actual.undefined), (expected.ignored, actual.ignored), (expected.inactive, actual.inactive), (expected.unknown, actual.unknown),
            (expected.scheduledEligible, actual.scheduledEligible), (expected.scheduledProductive, actual.scheduledProductive), (expected.scheduledUnknown, actual.scheduledUnknown)]
        for (lhs, rhs) in pairs { #expect(abs(lhs - rhs) < 0.001) }
        #expect(actual.date == expected.date)
    }
}
