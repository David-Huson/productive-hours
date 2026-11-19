import Foundation
import Testing
@testable import ActivityCore

@Test func liveMenuTotalsIncludePendingOnceAcrossMidnightAndCommit() {
    var settings = AppSettings(); settings.timezone = "UTC"
    let recorded = [Interval(start: 86_380_000, end: 86_390_000, source: Source(productivity: .productive), activity: .active)]
    let pending = [Interval(start: 86_390_000, end: 86_410_000, source: Source(productivity: .productive), activity: .passive)]
    let durable = Metrics.aggregate(recorded, settings: settings)
    let live = MenuBarMetrics.totals(recorded: durable, pending: pending, settings: settings)
    #expect(live.map(\.productive) == [20, 10])
    #expect(durable.reduce(0) { $0 + $1.productive } == 10)
    let committed = MenuBarMetrics.totals(recorded: Metrics.aggregate(recorded + pending, settings: settings), pending: [], settings: settings)
    #expect(committed.map(\.productive) == live.map(\.productive))
    let inactive = [Interval(start: 86_410_000, end: 86_420_000, source: Source(productivity: .productive), activity: .inactive)]
    #expect(MenuBarMetrics.totals(recorded: committed, pending: inactive, settings: settings).map(\.productive) == [20, 10])
}

@Test func menuPreferencesUpgradeAndRoundTrip() throws {
    let data = try JSONEncoder().encode(AppSettings())
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    json.removeValue(forKey: "menuBarMetrics"); json.removeValue(forKey: "menuBarShowSeconds")
    var settings = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(settings.menuBarMetrics == [.today, .week, .pace])
    #expect(settings.menuBarShowSeconds)
    settings.menuBarMetrics = []; settings.menuBarShowSeconds = false
    let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    #expect(restored.menuBarMetrics.isEmpty)
    #expect(!restored.menuBarShowSeconds)
}

@Test func compactMenuDurationDoesNotWrapAfter24Hours() {
    #expect(MenuBarMetrics.duration(90_061, showSeconds: true) == "25:01:01")
    #expect(MenuBarMetrics.duration(90_061, showSeconds: false) == "25:01")
    #expect(MenuBarMetrics.duration(0, showSeconds: true) == "0:00:00")
}
