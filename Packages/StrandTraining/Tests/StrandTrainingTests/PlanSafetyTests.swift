import XCTest
@testable import StrandTraining

/// What the safety layer holds back when a plan is built (Q67), and the planner's marks on the body (Q73).
final class PlanSafetyTests: XCTestCase {

    private var library: [TrainingExercise] { TrainingStarterCatalog.exercises + BundledExerciseCatalog.exercises }

    func testOpenWarningSignsBuildNoPlan() {
        var request = PlanRequest(daysPerWeek: 3)
        request.limits = PlanLimits(stop: true, holdWeights: true)
        let draft = PlanBuilder.draft(request, exercises: library, now: 1_000)
        XCTAssertTrue(draft.routines.isEmpty)
        XCTAssertEqual(draft.notes, [.stopped])
    }

    func testNoMaximalStrengthMeansNoSetBelowSix() {
        for experience in TrainingExperience.allCases {
            var request = PlanRequest(daysPerWeek: 3, experience: experience, emphasis: .strength)
            request.limits = PlanLimits(noMaxStrength: true)
            let draft = PlanBuilder.draft(request, exercises: library, now: 1_000)
            XCTAssertFalse(draft.routines.isEmpty)
            let lows = draft.routines.flatMap { $0.exercises.flatMap { $0.sets } }
                .filter { $0.phase == .work }.compactMap(\.repsMin)
            XCTAssertGreaterThanOrEqual(lows.min() ?? 0, PlanLimits.minimumReps, "\(experience)")
            XCTAssertEqual(draft.notes, [.noMaxStrength])
        }
    }

    func testPregnancyBuildsTheUsualPlanAndSaysTheWeightsHold() {
        var request = PlanRequest(daysPerWeek: 3)
        let usual = PlanBuilder.draft(request, exercises: library, now: 1_000)
        request.limits = PlanLimits(holdWeights: true, clearance: false)
        let held = PlanBuilder.draft(request, exercises: library, now: 1_000)
        XCTAssertEqual(held.routines.map { $0.exercises.map(\.exerciseId) },
                       usual.routines.map { $0.exercises.map(\.exerciseId) })
        XCTAssertEqual(held.notes, [.holdingWeights])
    }

    func testMaximalStrengthProgrammesAreRecognisedByTheirRepetitions() {
        let heavy = TrainingProgramCatalog.templates(exercises: library).filter(\.isMaxStrength).map(\.id)
        XCTAssertTrue(heavy.contains("stronglifts-5x5"))
        XCTAssertTrue(heavy.contains("greyskull-lp"))
        XCTAssertFalse(heavy.contains("own-fullbody-3"))
    }

    func testAPartMarkedOnThePlannerRunsFourteenDaysThenAsks() {
        let marks = BodyCare.marking([.knee], in: [], today: "2026-12-08")
        XCTAssertEqual(marks, [BodyCare.Mark(part: .knee, until: "2026-12-21", ask: true)])
        XCTAssertEqual(BodyCare.toAsk(marks, today: "2026-12-21"), [])
        XCTAssertEqual(BodyCare.toAsk(marks, today: "2026-12-22"), [.knee])
        XCTAssertEqual(BodyCare.answer(marks, part: .knee, stillHurts: false, today: "2026-12-22"), [])
        XCTAssertEqual(BodyCare.answer(marks, part: .knee, stillHurts: true, today: "2026-12-22"),
                       [BodyCare.Mark(part: .knee, until: "2027-01-04", ask: true)])
    }

    func testThePlannerKeepsAnOwnMarkAndDropsAnUnmarkedPart() {
        let own = BodyCare.Mark(part: .back, until: "2027-03-01")
        let hip = BodyCare.Mark(part: .hip, until: nil)
        let marks = BodyCare.marking([.back], in: [own, hip], today: "2026-12-08")
        XCTAssertEqual(marks, [own])
    }

    func testAMarkWithoutTheAskFieldStillDecodes() {
        let marks = BodyCare.decode(#"[{"part":"knee","until":"2026-12-31"}]"#)
        XCTAssertEqual(marks, [BodyCare.Mark(part: .knee, until: "2026-12-31")])
        XCTAssertEqual(BodyCare.toAsk(marks, today: "2027-01-02"), [])
    }

    func testTheNeckSparesCarriesAndRaises() {
        var request = PlanRequest(daysPerWeek: 4)
        request.spare = [.neck]
        let draft = PlanBuilder.draft(request, exercises: library, now: 1_000)
        let patterns = draft.slots.values.map(\.pattern)
        XCTAssertFalse(patterns.contains(.carry))
        XCTAssertFalse(patterns.contains(.shoulderIsolation))
    }
}
