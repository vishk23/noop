import XCTest
@testable import StrandTraining

final class PlanIntentTests: XCTestCase {
    func testUrgencyFollowsTheDateAndWhetherItMatters() {
        XCTAssertEqual(PlanIntent(goal: .stronger).urgency, .longTerm)
        XCTAssertEqual(PlanIntent(goal: .stronger, dueDay: "2027-03-01").urgency, .dated)
        XCTAssertEqual(PlanIntent(goal: .stronger, dueDay: "2027-03-01", important: true).urgency, .datedImportant)
        // "Important" without a date means nothing and is dropped.
        XCTAssertFalse(PlanIntent(goal: .stronger, important: true).important)
    }

    func testTheBuilderKeepsTheIntentWithThePlan() {
        let intent = PlanIntent(goal: .muscle, cue: .afterWork, place: .gym)
        let built = PlanBuilder.build(PlanRequest(intent: intent), exercises: [], now: 0)
        XCTAssertEqual(built.program.targets.intent, intent)
    }

    func testAPlanSavedBeforeIntentsStillDecodes() throws {
        let old = #"{"sessionsPerWeek":3}"#
        let targets = try JSONDecoder().decode(TrainingProgramTargets.self, from: Data(old.utf8))
        XCTAssertNil(targets.intent)
        XCTAssertEqual(targets.sessionsPerWeek, 3)
    }

    func testAGoalSuggestsAnEmphasis() {
        XCTAssertEqual(PlanIntent.emphasis(for: .stronger), .strength)
        XCTAssertEqual(PlanIntent.emphasis(for: .muscle), .hypertrophy)
        XCTAssertEqual(PlanIntent.emphasis(for: .everyday), .balanced)
    }
}
