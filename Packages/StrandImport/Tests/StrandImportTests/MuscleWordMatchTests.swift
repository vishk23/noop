import XCTest
@testable import StrandImport

/// A rule matches whole words (or their plural), never letters inside another word.
final class MuscleWordMatchTests: XCTestCase {
    func testWordsInsideOtherWordsDoNotMatch() {
        XCTAssertEqual(MuscleAttribution.muscles(for: "Narrow Grip Bench Press"), [.chest, .triceps])
        XCTAssertEqual(MuscleAttribution.muscles(for: "Medicine Ball Throw"), [])
    }

    func testPluralsAndSpellingsStillMatch() {
        XCTAssertEqual(MuscleAttribution.muscles(for: "Barbell Rows"), [.upperBack, .lats])
        XCTAssertEqual(MuscleAttribution.muscles(for: "Triceps Pushdown"), [.triceps])
        XCTAssertEqual(MuscleAttribution.muscles(for: "Walking Lunges"), [.quadriceps, .glutes])
        XCTAssertEqual(MuscleAttribution.muscles(for: "Butterfly"), [.chest])
    }
}
