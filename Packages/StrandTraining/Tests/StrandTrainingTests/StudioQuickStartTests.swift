import XCTest
@testable import StrandTraining

/// Quick start (round 2 B.4.3).
final class StudioQuickStartTests: XCTestCase {

    func testWithoutOwnDataTheDefaultsHold() {
        let p = AthleteProfile(computedFor: "2026-01-05")
        XCTAssertEqual(StudioAvailability.quick(days: 3, minutes: 45, profile: p).days.map(\.weekday),
                       [.monday, .wednesday, .saturday])
        XCTAssertEqual(StudioAvailability.quick(days: 5, minutes: 30, profile: p).weeklyMinutes, 150)
    }

    func testOwnBestDaysComeFirstAndSpacedApart() {
        var p = AthleteProfile(computedFor: "2026-01-05")
        let rates: [TrainingWeekday: Double] = [.monday: 0.5, .tuesday: 0.9, .wednesday: 0.85, .thursday: 0.4,
                                                .friday: 0.3, .saturday: 0.8, .sunday: 0.2]
        p.adherenceByWeekday = rates.mapValues { StudioEstimate(value: $0, basis: .personal, observations: 8) }
        p.usualStartByWeekday = [.tuesday: 18 * 60]
        let week = StudioAvailability.quick(days: 3, minutes: 60, profile: p)
        XCTAssertEqual(week.days.map(\.weekday), [.tuesday, .thursday, .saturday],
                       "Wednesday is better but next to Tuesday; Thursday is the best day a day apart")
        XCTAssertEqual(week.day(.tuesday)?.preferredStart, 18 * 60)
    }
}
