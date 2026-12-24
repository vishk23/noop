import XCTest
@testable import StrandCore
import StrandTraining

final class StudioSessionRecordTests: XCTestCase {
    func testEveryFamilyMapsToACatalogueSport() {
        for family in PlannedDay.Family.allCases where family != .other {
            let name = StudioSessionRecord.workoutSport(family, title: "x")
            XCTAssertNotNil(WorkoutCatalog.sport(named: name), "\(family) -> \(name)")
        }
        XCTAssertEqual(StudioSessionRecord.workoutSport(.other, title: "Football"), "Football")
    }

    func testAGuidedSessionBecomesAManualWorkoutWithoutStrain() throws {
        let session = StudioSession(id: "s", family: .running, effort: .easy, title: "Easy run", weekday: .monday,
                                    minutes: 40, content: .fixed)
        XCTAssertNil(StudioSessionRecord.workout(session, activeSeconds: 30, startTs: 9_000, endTs: 10_000))
        // 18:00 to 18:45 with a five-minute pause: the row keeps the wall-clock window, the duration the active time.
        let row = try XCTUnwrap(StudioSessionRecord.workout(session, activeSeconds: 2_400, startTs: 64_800,
                                                            endTs: 67_500))
        XCTAssertEqual(row.startTs, 64_800)
        XCTAssertEqual(row.endTs, 67_500)
        XCTAssertEqual(row.durationS, 2_400)
        XCTAssertNil(row.notes)
        XCTAssertEqual(row.sport, "Running")
        XCTAssertEqual(row.source, "manual")
        XCTAssertNil(row.strain)
    }
}
