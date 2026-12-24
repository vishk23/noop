import XCTest
import StrandAnalytics
import StrandTraining
@testable import StrandCore

/// The coach's brief for the strength planner (K1 to K7): its answers fill the cards, the wearer's wish wins until
/// they take the coach's recommendation, health is only ever a suggestion, and the core builds the plan.
final class PlanCoachBriefTests: XCTestCase {

    private var library: [TrainingExercise] { TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises }

    private let input: [String: Any] = [
        "goal": "muscle", "days_per_week": 6, "minutes": 45, "place": "gym", "experience": "intermediate",
        "focus": ["back"], "spare": ["knee", "elbowz"],
        "health": ["pulse_medication": true, "warning_signs": ["made up"]],
        "wishes": [["exercise": "Barbell Bench Press"], ["exercise": "Back Squat", "avoid": true]],
        "critiques": [["lever": "days", "wish": "Six days", "recommendation": "Four days",
                       "why": "Six days leave too little rest at your sleep.", "wish_value": "6",
                       "recommended_value": "4"]],
        "rationale": "Built around the back."]

    func testTheToolInputFillsTheCardsAndDropsWhatItDoesNotKnow() throws {
        let brief = try XCTUnwrap(PlanCoachBrief.parse(input, message: "Ich will einen breiten Rücken"))
        XCTAssertEqual(brief.goal, .muscle)
        XCTAssertEqual(brief.daysPerWeek, 6)
        XCTAssertEqual(brief.spare, [.knee])
        XCTAssertEqual(brief.health?.warningSigns, [])
        XCTAssertEqual(brief.health?.pulseMedication, true)
        XCTAssertEqual(brief.message, "Ich will einen breiten Rücken")
        XCTAssertNil(PlanCoachBrief.parse(["rationale": "nothing"], message: nil))
        XCTAssertEqual(PlanCoachBrief.decode(brief.encoded()), brief)
    }

    func testTheWishWinsUntilTheRecommendationIsTaken() throws {
        let brief = try XCTUnwrap(PlanCoachBrief.parse(input, message: nil))
        let base = PlanRequest(equipment: Set(library.flatMap(\.equipmentIds)))
        XCTAssertEqual(brief.request(over: base, library: library).daysPerWeek, 6)
        let taken = brief.request(over: base, library: library, recommended: [brief.critiques[0].id])
        XCTAssertEqual(taken.daysPerWeek, 4)
        XCTAssertEqual(taken.minutesPerSession, 45)
        XCTAssertEqual(taken.focus, [.back])
    }

    func testWishedExercisesArePinnedAndUnwantedOnesStayOut() throws {
        let brief = try XCTUnwrap(PlanCoachBrief.parse(input, message: nil))
        var base = PlanRequest(daysPerWeek: 3, equipment: Set(library.flatMap(\.equipmentIds)))
        base = brief.request(over: base, library: library)
        let plan = PlanBuilder.draft(base, exercises: library, now: 0)
        let ids = Set(plan.routines.flatMap { $0.exercises.map(\.exerciseId) })
        let bench = PlanCoachBrief.resolve(["Barbell Bench Press"], in: library).first
        let squat = PlanCoachBrief.resolve(["Back Squat"], in: library).first
        XCTAssertNotNil(bench)
        XCTAssertNotNil(squat)
        if let bench { XCTAssertTrue(ids.contains(bench.id)) }
        if let squat {
            let key = ExerciseIdentity.key(squat)
            let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let keys = plan.routines.flatMap(\.exercises).compactMap { byId[$0.exerciseId].map(ExerciseIdentity.key) }
            XCTAssertFalse(keys.contains(key))
        }
    }

    func testHealthOnlySuggestsAndNeverClearsAnAnswer() throws {
        let brief = PlanCoachBrief(health: .init(warningSigns: ["dizziness"], lifeState: "pregnant",
                                                 knownCondition: true, pulseMedication: false))
        var given = TrainingSafety.Settings()
        given.pulseMedication = true
        let suggested = try XCTUnwrap(brief.healthSuggestion(over: given, today: "2026-12-08"))
        XCTAssertEqual(suggested.warningSigns, [.dizziness])
        XCTAssertEqual(suggested.lifeState, .pregnant)
        XCTAssertEqual(suggested.knownCondition, true)
        XCTAssertEqual(suggested.pulseMedication, true, "the wearer's own answer stands")
        XCTAssertNil(PlanCoachBrief().healthSuggestion(over: given, today: "2026-12-08"))
    }

    func testSafetyHoldsWhateverTheWish() throws {
        let brief = try XCTUnwrap(PlanCoachBrief.parse(input, message: nil))
        var base = PlanRequest(equipment: Set(library.flatMap(\.equipmentIds)))
        base.limits = PlanLimits(stop: true)
        let draft = PlanBuilder.draft(brief.request(over: base, library: library), exercises: library, now: 0)
        XCTAssertTrue(draft.routines.isEmpty)
        XCTAssertEqual(draft.notes.first, .stopped)
    }
}
