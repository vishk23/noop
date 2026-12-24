import XCTest
@testable import StrandAnalytics

final class WorkoutRouteSplitsTests: XCTestCase {
    // Heading north: 0.001° of latitude is about 111.2 m.
    func walk(from start: Double, metersPerSecond: Double, seconds: Int, lat0: Double) -> [(seconds: Double, lat: Double, lon: Double)] {
        (0...seconds).map { (seconds: start + Double($0), lat: lat0 + Double($0) * metersPerSecond / 111_195, lon: 8.0) }
    }

    func testSplitsAreInterpolatedInsideTheRoute() {
        let pts = walk(from: 1000, metersPerSecond: 4, seconds: 600, lat0: 50)   // 2.4 km at 4:10 /km
        let (t, active) = WorkoutRecordingTimeline.fromRoute(points: pts, splitLengthM: 1000)
        let s = t.sections(at: active)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s[0].duration, 250, accuracy: 1)
        XCTAssertEqual(s[1].duration, 250, accuracy: 1)
        XCTAssertTrue(s[2].partial)
        XCTAssertFalse(s[0].interrupted)
    }

    func testAGapIsUnknownMovementAndNotActiveTime() {
        let a = walk(from: 0, metersPerSecond: 4, seconds: 150, lat0: 50)
        let b = walk(from: 450, metersPerSecond: 4, seconds: 200, lat0: 50.02)   // five minutes later, elsewhere
        let (t, active) = WorkoutRecordingTimeline.fromRoute(points: a + b, heartRate: [(seconds: 460, bpm: 150)],
                                                             splitLengthM: 1000)
        XCTAssertEqual(active, 350, accuracy: 0.5)
        XCTAssertEqual(t.distanceM, 1400, accuracy: 5)   // the jump is not counted
        let s = t.sections(at: active)
        XCTAssertTrue(s[0].interrupted)
        XCTAssertEqual(t.readings.first?.seconds ?? 0, 160, accuracy: 0.5)
    }
}
