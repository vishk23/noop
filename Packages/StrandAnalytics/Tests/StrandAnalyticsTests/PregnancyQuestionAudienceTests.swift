import XCTest
@testable import StrandAnalytics

/// Who the training plan asks about pregnancy (`CycleAudience.asksPregnancy`).
final class PregnancyQuestionAudienceTests: XCTestCase {
    func testAProfileNeverSetReadsMaleAndIsNotAsked() {
        XCTAssertFalse(CycleAudience.asksPregnancy(sex: nil, bodyFormulaSex: ""))
    }

    func testAManIsNotAsked() {
        XCTAssertFalse(CycleAudience.asksPregnancy(sex: "male", bodyFormulaSex: ""))
        XCTAssertFalse(CycleAudience.asksPregnancy(sex: " Male ", bodyFormulaSex: "female"))
    }

    func testAWomanIsAsked() {
        XCTAssertTrue(CycleAudience.asksPregnancy(sex: "female", bodyFormulaSex: ""))
    }

    func testANonbinaryProfileIsAskedOnlyWithTheFemaleBodyFormulas() {
        XCTAssertTrue(CycleAudience.asksPregnancy(sex: "nonbinary", bodyFormulaSex: "female"))
        XCTAssertFalse(CycleAudience.asksPregnancy(sex: "nonbinary", bodyFormulaSex: "male"))
        XCTAssertFalse(CycleAudience.asksPregnancy(sex: "nonbinary", bodyFormulaSex: ""))
    }
}
