import XCTest
@testable import StrandTraining

/// Weekly hard sets per muscle group by experience, capped by the time the wearer has (Q21).
final class VolumeTargetsTests: XCTestCase {
    func testRangesFollowThePlan() {
        XCTAssertEqual(VolumeTargets.range(.beginner), 6...10)
        XCTAssertEqual(VolumeTargets.range(.intermediate), 10...16)
        XCTAssertEqual(VolumeTargets.range(.advanced), 12...20)
    }

    func testVerdictAgainstTheRange() {
        XCTAssertEqual(VolumeTargets.verdict(weeklySets: 5, experience: .beginner), .under)
        XCTAssertEqual(VolumeTargets.verdict(weeklySets: 8.5, experience: .beginner), .within)
        XCTAssertEqual(VolumeTargets.verdict(weeklySets: 22, experience: .advanced), .over)
    }

    func testTimeCapsTheWeek() {
        XCTAssertEqual(VolumeTargets.weeklyCeiling(sessionMinutes: 30, days: 2), 20)
        let roomy = VolumeTargets.targets(focus: [.chest, .back], experience: .intermediate, sessionMinutes: 60, days: 3)
        XCTAssertEqual(roomy[.chest], 10)
        let tight = VolumeTargets.targets(focus: [.chest, .back, .legs], experience: .intermediate,
                                          sessionMinutes: 30, days: 2)
        XCTAssertEqual(tight[.legs], 6, "20 sets a week shared by three groups")
    }
}
