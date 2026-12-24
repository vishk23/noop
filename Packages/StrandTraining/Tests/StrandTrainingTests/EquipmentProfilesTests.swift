import XCTest
@testable import StrandTraining

final class EquipmentProfilesTests: XCTestCase {
    func testTodayOverrideCountsForTodayOnly() {
        var p = EquipmentProfiles()
        p.saved["home"] = ["dumbbell", "Band"]
        p.todayPlace = .home; p.todayDay = "2026-12-01"
        XCTAssertEqual(p.effective(usual: ["barbell"], today: "2026-12-01"), ["dumbbell", "band"])
        XCTAssertEqual(p.effective(usual: ["barbell"], today: "2026-12-02"), ["barbell"])
        XCTAssertEqual(EquipmentProfiles.decode(p.encode()), p)
        // A place with nothing saved changes nothing.
        p.todayPlace = .away
        XCTAssertEqual(p.effective(usual: ["barbell"], today: "2026-12-01"), ["barbell"])
    }
}
