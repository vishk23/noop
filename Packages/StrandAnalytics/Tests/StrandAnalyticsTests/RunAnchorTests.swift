import XCTest
@testable import StrandAnalytics

/// The running planner's anchor, predictions and pace zones (Q35, Q36, Q40), checked against Daniels's published
/// VDOT tables (a 20:00 5 km is a VDOT of about 49.8; its equivalents 41:21, 1:31:35 and 3:10:49).
final class RunAnchorTests: XCTestCase {
    private let fiveK20 = RunAnchor.Performance(day: "2026-11-20", meters: 5_000, seconds: 1_200, source: .race)

    func testVdotMatchesDanielsTable() {
        let v = RunAnchor.vdot(meters: 5_000, seconds: 1_200)!
        XCTAssertEqual(v, 49.8, accuracy: 0.2)
    }

    func testEquivalentTimesMatchDanielsTable() {
        let v = RunAnchor.vdot(meters: 5_000, seconds: 1_200)!
        XCTAssertEqual(RunAnchor.equivalentSeconds(vdot: v, meters: 10_000)!, 41 * 60 + 21, accuracy: 20)
        XCTAssertEqual(RunAnchor.equivalentSeconds(vdot: v, meters: 21_097.5)!, 91 * 60 + 35, accuracy: 45)
        XCTAssertEqual(RunAnchor.equivalentSeconds(vdot: v, meters: 42_195)!, 190 * 60 + 49, accuracy: 90)
        XCTAssertEqual(RunAnchor.equivalentSeconds(vdot: v, meters: 5_000)!, 1_200, accuracy: 1)
    }

    func testRiegelUsesItsExponent() {
        XCTAssertEqual(RunAnchor.riegelSeconds(from: fiveK20, toMeters: 10_000), 1_200 * pow(2, 1.06), accuracy: 1e-6)
    }

    func testEffortsOutsideRiegelsRangeAreNoAnchor() {
        XCTAssertNil(RunAnchor.vdot(meters: 800, seconds: 150))
        XCTAssertNil(RunAnchor.vdot(meters: 50_000, seconds: 240 * 60))
    }

    func testRacesComeBeforeGpsAndGpsBeforeAMeasurement() {
        let gps = RunAnchor.Performance(day: "2026-11-25", meters: 5_000, seconds: 1_100, source: .gps)
        let measured = (day: "2026-11-01", value: 55.0)
        let a = RunAnchor.resolve(performances: [fiveK20, gps], measured: measured, today: "2026-11-30")!
        XCTAssertEqual(a.source, .race, "a race wins over a faster GPS effort")
        XCTAssertEqual(RunAnchor.resolve(performances: [gps], measured: measured, today: "2026-11-30")!.source, .gps)
        let m = RunAnchor.resolve(performances: [], measured: measured, today: "2026-11-30")!
        XCTAssertEqual(m.source, .measuredVO2)
        XCTAssertEqual(m.vdot, 55)
        XCTAssertNil(RunAnchor.resolve(performances: [], measured: nil, today: "2026-11-30"))
    }

    func testOldPerformancesAreNoAnchorAndAnAgedOneWidens() {
        XCTAssertNil(RunAnchor.resolve(performances: [fiveK20], measured: nil, today: "2027-01-30"),
                     "older than eight weeks")
        let aged = RunAnchor.resolve(performances: [fiveK20], measured: nil, today: "2027-01-05")!
        XCTAssertTrue(aged.aged)
        let fresh = RunAnchor.resolve(performances: [fiveK20], measured: nil, today: "2026-11-30")!
        XCTAssertFalse(fresh.aged)
        let wide = RunAnchor.predictions(aged).first { $0.distance == .tenK }!
        let narrow = RunAnchor.predictions(fresh).first { $0.distance == .tenK }!
        XCTAssertGreaterThan(wide.slowest - wide.fastest, narrow.slowest - narrow.fastest)
    }

    func testPredictionsCarryARangeAroundBothModels() {
        let a = RunAnchor.resolve(performances: [fiveK20], measured: nil, today: "2026-11-30")!
        let ps = RunAnchor.predictions(a)
        XCTAssertEqual(ps.map(\.distance), RunAnchor.RaceDistance.allCases)
        for p in ps {
            XCTAssertLessThan(p.fastest, p.seconds)
            XCTAssertGreaterThan(p.slowest, p.seconds)
        }
        XCTAssertTrue(ps.last!.needsLongRuns)
        let half = ps.first { $0.distance == .half }!
        XCTAssertLessThanOrEqual(half.fastest, min(RunAnchor.riegelSeconds(from: fiveK20, toMeters: 21_097.5),
                                                   RunAnchor.equivalentSeconds(vdot: a.vdot, meters: 21_097.5)!))
    }

    func testOnlyRunsWithDistanceAndTimeArePerformances() {
        let p = RunAnchor.performances([(day: "2026-11-20", sport: "Running", meters: 5_000, seconds: 1_500),
                                        (day: "2026-11-21", sport: "Walking", meters: 5_000, seconds: 3_000),
                                        (day: "2026-11-22", sport: "Outdoor Run", meters: nil, seconds: 1_800)])
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.source, .gps)
    }

    func testPaceZonesAreOrderedFromEasyToInterval() {
        let v = RunAnchor.vdot(meters: 5_000, seconds: 1_200)!
        let easy = RunAnchor.pace(.easy, vdot: v), threshold = RunAnchor.pace(.threshold, vdot: v)
        let interval = RunAnchor.pace(.interval, vdot: v)
        XCTAssertGreaterThan(easy.lowerBound, threshold.upperBound)
        XCTAssertGreaterThan(threshold.lowerBound, interval.upperBound)
        // Daniels's table for VDOT 50: threshold about 4:15 per km, interval about 3:55.
        XCTAssertEqual(threshold.lowerBound, 255, accuracy: 12)
        XCTAssertEqual(interval.lowerBound, 235, accuracy: 12)
    }
}
