import XCTest
@testable import StrandCore
import StrandAnalytics
import StrandTraining
import WhoopStore

/// The one target weight and the Studio's weight picture (round-2 plan C.P3.1, C.P3.2).
final class StudioWeightPictureTests: XCTestCase {
    func testTheWeightGoalWinsOverTheDietPlansGoalWeight() throws {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let plan = DietPlan(goal: .lose, goalWeightKg: 75, startDay: "2026-01-05", startWeightKg: 90)
        let goal = WeightGoalSource.GoalValues(target: 78, baseline: 88, createdAt: created)
        XCTAssertEqual(WeightGoalSource.resolve(goal: goal, plan: plan)?.target, 78)
        XCTAssertEqual(WeightGoalSource.resolve(goal: goal, plan: plan)?.baseline, 88)
        // A goal without a target leaves the plan's own goal weight.
        let empty = WeightGoalSource.GoalValues(target: nil, baseline: nil, createdAt: created)
        XCTAssertEqual(WeightGoalSource.resolve(goal: empty, plan: plan)?.target, 75)
        XCTAssertEqual(WeightGoalSource.resolve(goal: nil, plan: plan)?.baseline, 90)
        var keep = plan; keep.goal = .maintain
        XCTAssertNil(WeightGoalSource.resolve(goal: nil, plan: keep))
    }

    func testThePictureReachesTheTargetAndSlowsOnTheWay() throws {
        let p = try XCTUnwrap(StudioWeightPicture.make(startKg: 90, targetKg: 80, rateKgPerWeek: -0.5, week: [],
                                                       hasDietPlan: false))
        let weeks = try XCTUnwrap(p.goalWeeks)
        // Without the burn shrinking 20 weeks would do; the shrinking burn makes it longer.
        XCTAssertGreaterThan(weeks.lowerBound, 16)
        XCTAssertEqual(p.holdFromWeek, weeks.lowerBound)
        // The slowing week is the forecast's own, recomputed by hand from the middle line.
        let mid = p.forecast.weeks.map(\.midKg)
        let changes = zip(mid, mid.dropFirst()).map { $0 - $1 }
        let early = changes.prefix(4).reduce(0, +) / 4
        if let w = p.plateauWeek {
            XCTAssertLessThan(changes[w - 1], early / 2)
            XCTAssertTrue(changes[4..<(w - 1)].allSatisfy { $0 >= early / 2 })
        }
        XCTAssertNil(p.trainingShare, "no share without a diet plan")
        XCTAssertNil(StudioWeightPicture.make(startKg: 90, targetKg: 80, rateKgPerWeek: 0.2, week: [], hasDietPlan: true))
        XCTAssertNil(StudioWeightPicture.make(startKg: 90, targetKg: 80, rateKgPerWeek: nil, week: [], hasDietPlan: true))
    }

    func testTrainingsShareIsABandAroundItsNetEnergy() throws {
        let run = StudioSession(id: "r", family: .running, effort: .easy, title: "Run", weekday: .monday, minutes: 60,
                                content: .fixed)
        let p = try XCTUnwrap(StudioWeightPicture.make(startKg: 80, targetKg: 75, rateKgPerWeek: -0.5,
                                                       week: [run, run], hasDietPlan: true))
        // (8 − 1) × 80 kg × 2 h = 1120 kcal against 0.5 × 7700 = 3850 kcal: about 29 %, ±30 %.
        let share = try XCTUnwrap(p.trainingShare)
        XCTAssertEqual(share.lowerBound, 1120.0 / 3850 * 0.7, accuracy: 1e-9)
        XCTAssertEqual(share.upperBound, 1120.0 / 3850 * 1.3, accuracy: 1e-9)
    }
}

/// The one low-energy rule (round-2 plan C.P3.4.5, S50).
final class StudioLowEnergyTests: XCTestCase {
    func testLowEnergyNeedsBothSignalsAndNoPeriod() {
        XCTAssertTrue(TrainingSafety.lowEnergy(ateTooLittle: true, highTrainingVolume: true))
        XCTAssertFalse(TrainingSafety.lowEnergy(ateTooLittle: true, highTrainingVolume: false))
        XCTAssertFalse(TrainingSafety.lowEnergy(ateTooLittle: false, highTrainingVolume: true))
        // A male wearer, no cycle tracking: the RED-S constraint stays off, the low-energy rule still reads.
        let c = TrainingSafety.constraints(.init(), TrainingSafety.Inputs(inDeficit: true, highTrainingVolume: true))
        XCTAssertFalse(c.professionalNote)
    }
}

/// The health goal's food week (round-2 plan C.P3.4.6, S50).
final class StudioFoodWeekTests: XCTestCase {
    private func entry(_ day: String, _ id: String, grams: Double) -> FoodLogEntry {
        FoodLogEntry(id: UUID().uuidString, loggedAt: 0, day: day, foodId: id, name: id, grams: grams, per100g: nil,
                     totals: ["energy_kcal": 300], origin: .search, createdAt: 0, updatedAt: 0)
    }

    func testTheLineNeedsFourDaysAndCountsGrainDays() throws {
        let facts: [String: FoodScore.FoodFacts] = ["veg": .init(shares: [.vegetables: 1]),
                                                    "oats": .init(wholeGrainShare: 1)]
        var entries = ["2026-03-02", "2026-03-03", "2026-03-04"].map { entry($0, "veg", grams: 240) }
        XCTAssertNil(StudioNutrition.foodWeek(entries: entries, lastDay: "2026-03-08", facts: facts, male: nil))
        entries.append(entry("2026-03-05", "veg", grams: 240))
        entries.append(entry("2026-03-05", "oats", grams: 40))
        entries.append(entry("2026-03-06", "oats", grams: 10))
        let week = try XCTUnwrap(StudioNutrition.foodWeek(entries: entries, lastDay: "2026-03-08", facts: facts,
                                                          male: nil))
        XCTAssertEqual(week.loggedDays, 5)
        XCTAssertEqual(week.vegetablesPerDay, 4 * 3.0 / 5, accuracy: 1e-9)
        XCTAssertEqual(week.wholeGrainDays, 1)
        XCTAssertNil(StudioNutrition.foodWeek(entries: entries, lastDay: "2026-03-08", facts: facts, male: nil,
                                              options: .init(fiberForGrains: true))?.wholeGrainDays)
    }
}

/// The coach's weekly Studio review (round-2 plan C.P6, S52).
final class StudioCoachReviewTests: XCTestCase {
    func testTheSwitchIsOnByDefaultAndNeedsAPlan() {
        XCTAssertTrue(StudioCoachReview.isOn(nil))
        XCTAssertFalse(StudioCoachReview.isOn(false))
        XCTAssertTrue(StudioCoachReview.applies(switchOn: true, hasActivePlan: true))
        XCTAssertFalse(StudioCoachReview.applies(switchOn: true, hasActivePlan: false))
        XCTAssertFalse(StudioCoachReview.applies(switchOn: false, hasActivePlan: true))
    }

    func testTheInstructionOffersADraftNeverAnAppliedChange() {
        let text = StudioCoachReview.instruction(toolsActive: true)
        XCTAssertTrue(text.contains("revise_training_plan"))
        XCTAssertTrue(text.contains("never say it was applied"))
        XCTAssertFalse(StudioCoachReview.instruction(toolsActive: false).contains("revise_training_plan"))
    }
}
