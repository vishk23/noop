import XCTest
@testable import StrandCore

final class SportNameSplitTests: XCTestCase {
    func testACatalogueNameStaysWhole() {
        for name in ["CrossFit", "Hurling/Camogie"] { XCTAssertEqual(WorkoutSource.splitCamelCase(name), name) }
        XCTAssertEqual(WorkoutSource.splitCamelCase("TraditionalStrengthTraining"), "Traditional Strength Training")
        XCTAssertEqual(WorkoutSource.ouraSport("strengthTraining"), "Strength Training")
        XCTAssertEqual(WorkoutSource.ouraSport("crossFit"), "Cross Fit", "a stored name must not change")
    }
}
