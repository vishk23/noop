import XCTest
@testable import NoopCore

/// `plan.asksPregnancy`: the Android plan board's gate, answered by the shared rule.
final class CorePlanPregnancyQuestionTests: XCTestCase {
    func testTheOpFollowsTheSharedRule() async {
        let unset = await CoreCall.run("plan.asksPregnancy", "{}")
        let male = await CoreCall.run("plan.asksPregnancy", #"{"sex":"male"}"#)
        let female = await CoreCall.run("plan.asksPregnancy", #"{"sex":"female"}"#)
        let nonbinary = await CoreCall.run("plan.asksPregnancy", #"{"sex":"nonbinary","bodyFormulaSex":"female"}"#)
        XCTAssertEqual([unset, male, female, nonbinary], ["false", "false", "true", "true"])
    }
}
