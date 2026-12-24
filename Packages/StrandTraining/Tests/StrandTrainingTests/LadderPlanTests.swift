import XCTest
@testable import StrandTraining

/// The walking plan and the simple running plan (Training Load plan Q37 to Q39, Q69, Q73, Q75).
final class LadderPlanTests: XCTestCase {
    private func plan(_ kind: LadderPlan.Kind = .run, tier: LadderPlan.Tier = .beginner,
                      startStep: Int = 0) -> LadderPlan {
        LadderPlan(kind: kind, tier: tier, weekdays: [.monday, .wednesday, .saturday], startedOn: "2026-11-30",
                   startStep: startStep)
    }

    private func done(_ day: String, _ kind: LadderPlan.Kind = .run, pain: Bool = false) -> PlannedDay {
        PlannedDay(id: "\(kind.rawValue)Plan:\(day)", day: day, source: kind.source, intent: .easy, family: kind.family,
                   title: "", status: .done, completionEvidence: pain ? LadderProgress.painEvidence : nil,
                   createdAt: 1, updatedAt: 1)
    }

    func testTheLaddersGrowAndHoldNoIntervalsForBeginners() {
        let walk = LadderCatalog.walking
        XCTAssertEqual(walk.first?.minutes, 15)
        XCTAssertTrue(walk.prefix(6).allSatisfy { $0.intent == .easy }, "minutes first")
        XCTAssertTrue(walk.contains { $0.blocks.contains { $0.kind == .briskWalk } })
        XCTAssertTrue(walk.last?.blocks.contains { $0.kind == .incline } ?? false, "hills last")
        let run = LadderCatalog.runWalk
        XCTAssertTrue(run.allSatisfy { $0.intent == .easy }, "no intervals: a beginner's every step is easy")
        XCTAssertEqual(run.last?.blocks.first { $0.kind == .easyRun }?.minutes, 30, "thirty minutes in one go")
        XCTAssertEqual(Set(walk.map(\.id)).count, walk.count, "stable unique ids")
    }

    func testTwoPainFreeSessionsMoveOneStep() {
        let p = plan()
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: [], today: "2026-11-30"), 0)
        let two = [done("2026-11-30"), done("2026-12-02")]
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: two, today: "2026-12-03"), 1)
        let painful = [done("2026-11-30"), done("2026-12-02", pain: true), done("2026-12-05")]
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: painful, today: "2026-12-05"), 0,
                       "a painful session starts the count again")
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: two, today: "2026-12-03", holdProgression: true), 0,
                       "the safety layer holds the step")
    }

    func testABreakRepeatsTheStepOrGoesTwoBack() {
        let p = plan(startStep: 4)
        // Eight days between sessions: the count starts again.
        let repeatGap = [done("2026-11-30"), done("2026-12-08")]
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: repeatGap, today: "2026-12-08"), 4)
        // Fifteen days: two steps back.
        let backGap = [done("2026-11-30"), done("2026-12-15"), done("2026-12-17")]
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: backGap, today: "2026-12-17"), 3,
                       "back to 2, then two sessions up to 3")
        XCTAssertEqual(LadderProgress.currentStep(plan: p, done: [done("2026-11-30")], today: "2026-12-20"), 2,
                       "a break still running goes back too")
    }

    func testTheWeekHasOneEntryPerPlanDayWithStableIdsAndItsBlocks() {
        let p = plan()
        let week = LadderProgress.entries(plan: p, from: "2026-11-30", to: "2026-12-06", step: 2,
                                          longestRecentMinutes: 40, now: 5)
        XCTAssertEqual(week.map(\.day), ["2026-11-30", "2026-12-02", "2026-12-05"])
        XCTAssertEqual(week.first?.id, "runPlan:2026-11-30")
        XCTAssertEqual(week.first?.source, .runPlan)
        XCTAssertEqual(week.first?.family, .running)
        XCTAssertEqual(week.first.flatMap(LadderProgress.step(of:)), LadderCatalog.runWalk[2])
        XCTAssertEqual(week.first?.durationMin, LadderCatalog.runWalk[2].minutes)
    }

    func testLighterWeeksAndTheLightWeekAfterABreakGoOneDown() {
        let p = plan()
        // The plan's third week (beginner) is lighter.
        let third = LadderProgress.entries(plan: p, from: "2026-12-14", to: "2026-12-14", step: 5,
                                           longestRecentMinutes: 60, now: 1)
        XCTAssertEqual(third.first?.title, LadderCatalog.runWalk[4].id)
        let back = LadderProgress.entries(plan: p, from: "2026-12-07", to: "2026-12-07", step: 5,
                                          longestRecentMinutes: 60, lightWeek: true, now: 1)
        XCTAssertEqual(back.first?.title, LadderCatalog.runWalk[4].id)
    }

    func testNoSessionAboveTenPercentOverTheLongestRecentOneWithAFloor() {
        let ladder = LadderCatalog.easyRuns
        // Longest recent 40 min: 44 at most, so 40 is the longest step allowed.
        XCTAssertEqual(LadderProgress.capped(step: 5, ladder: ladder, longestRecentMinutes: 40), 2)
        // After a long break nothing recent: the floor keeps the first step possible.
        XCTAssertEqual(LadderProgress.capped(step: 3, ladder: LadderCatalog.walking, longestRecentMinutes: nil), 1)
    }

    func testLeisureAddsOneSteadierSessionFromTheNinthWeek() {
        let p = plan(tier: .leisure)
        let early = LadderProgress.entries(plan: p, from: "2026-12-07", to: "2026-12-13", step: 2,
                                           longestRecentMinutes: 60, now: 1)
        XCTAssertTrue(early.allSatisfy { $0.intent == .easy })
        // Week 9 starts 2027-01-25; week 9 is not a lighter week (every fourth: 4, 8, 12).
        let later = LadderProgress.entries(plan: p, from: "2027-01-25", to: "2027-01-31", step: 2,
                                           longestRecentMinutes: 60, now: 1)
        XCTAssertEqual(later.filter { $0.intent == .moderate }.map(\.day), ["2027-01-30"])
        XCTAssertGreaterThanOrEqual(Double(later.filter { $0.intent == .easy }.count) / Double(later.count), 0.66)
    }

    func testTheSettingsRoundTrip() {
        let p = plan(.walk, startStep: 3)
        XCTAssertEqual(LadderPlan.decode(p.encoded()), p)
        XCTAssertEqual(p.tier, .beginner, "the walking plan has one ladder")
        XCTAssertNil(LadderPlan.decode("nonsense"))
        XCTAssertEqual(LadderPlan.Kind.walk.settingsKey, "training.walkPlan")
    }
}

/// The strength plan never asks for more while the safety layer holds it or in the light week after a break.
final class ProgressionLimitTests: XCTestCase {
    private let up = ProgressionPrescription(weightKg: 62.5, reps: 8, setCount: 4, durationS: nil,
                                             reason: .successfulSession)

    func testNothingHeldReturnsThePrescription() {
        XCTAssertEqual(TrainingProgressionEngine.limited(up, hold: false, lightWeek: false, currentWeightKg: 60,
                                                         currentReps: 8, currentSets: 3, currentDurationS: nil), up)
    }

    func testHoldKeepsLastTimesTargetButLetsADeloadDown() {
        let held = TrainingProgressionEngine.limited(up, hold: true, lightWeek: false, currentWeightKg: 60,
                                                     currentReps: 8, currentSets: 3, currentDurationS: nil)
        XCTAssertEqual(held.weightKg, 60); XCTAssertEqual(held.setCount, 3); XCTAssertEqual(held.reason, .heldBySafety)
        let deload = ProgressionPrescription(weightKg: 54, reps: 8, setCount: 3, durationS: nil, reason: .stalledDeload)
        XCTAssertEqual(TrainingProgressionEngine.limited(deload, hold: true, lightWeek: false, currentWeightKg: 60,
                                                         currentReps: 8, currentSets: 3, currentDurationS: nil).weightKg, 54)
    }

    func testTheLightWeekOffersSixtyPercentOfTheSetsAtTheLastWeight() {
        let light = TrainingProgressionEngine.limited(up, hold: false, lightWeek: true, currentWeightKg: 60,
                                                      currentReps: 8, currentSets: 5, currentDurationS: nil)
        XCTAssertEqual(light.setCount, 3)
        XCTAssertEqual(light.weightKg, 60)
        XCTAssertEqual(light.reason, .lightWeek)
        XCTAssertEqual(TrainingProgressionEngine.limited(up, hold: false, lightWeek: true, currentWeightKg: 60,
                                                         currentReps: 8, currentSets: 1, currentDurationS: nil).setCount, 1)
    }
}
