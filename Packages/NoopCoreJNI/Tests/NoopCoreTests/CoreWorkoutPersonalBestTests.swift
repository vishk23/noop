import XCTest
@testable import NoopCore

/// The best split on Android (`workout.personalBest`): a recorded route against the earlier ones of its sport.
final class CoreWorkoutPersonalBestTests: XCTestCase {
    /// A straight run north at a steady speed, one fix a second, for a little over two kilometres.
    private func route(speed: Double, startMs: Double = 0) -> [(ms: Double, lat: Double, lon: Double)] {
        let metersPerDegree = 111_195.0
        let seconds = Int(2_200 / speed)
        return (0...seconds).map { i in
            (ms: startMs + Double(i) * 1000, lat: 52 + Double(i) * speed / metersPerDegree, lon: 13)
        }
    }

    func testAFasterRunThanEveryEarlierOneIsNoted() {
        let best = CoreWorkoutSplits.personalBest(sport: "running", startTs: 1_800_000_000, points: route(speed: 3.5),
                                                  previous: [route(speed: 3.0), route(speed: 2.5)], imperial: false)
        XCTAssertEqual(best.kind, "personal-best")
        XCTAssertEqual(best.id, "personal-best:1800000000")
        XCTAssertEqual(best.numbers["meters"], 1000)
        XCTAssertLessThan(best.numbers["seconds"] ?? .infinity, best.numbers["previousSeconds"] ?? 0)
    }

    func testTheFirstRunAndASlowerOneAreNotRecords() {
        let first = CoreWorkoutSplits.personalBest(sport: "running", startTs: 1, points: route(speed: 3.5),
                                                   previous: [], imperial: false)
        XCTAssertNil(first.kind, "the first qualifying run is a baseline, not a best")
        let slower = CoreWorkoutSplits.personalBest(sport: "running", startTs: 2, points: route(speed: 2.5),
                                                    previous: [route(speed: 3.5)], imperial: false)
        XCTAssertNil(slower.kind)
    }
}
