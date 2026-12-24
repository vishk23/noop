import XCTest
import StrandAnalytics
import StrandTraining
@testable import StrandCore

// Analysis migration required: no. Tests of a computation on read.

final class ModelLearningTests: XCTestCase {

    let band = StudioEstimate(value: 105, low: 100, high: 110, basis: .personal, observations: 10)

    func block(_ outlooks: [StudioGoalOutlook], days: [StudioForecast.Day] = []) -> ModelLearning.Prediction {
        ModelLearning.Prediction(forecast: StudioForecast(days: days, outlooks: outlooks, valleys: []),
                                 startDay: "2027-01-04", endDay: "2027-01-31")
    }

    var strengthOutlook: StudioGoalOutlook {
        StudioGoalOutlook(goalId: "s", measure: .oneRepMaxKg, now: 100, expected: band, coverage: 1)
    }

    /// Weekly gain observations the prior rested on: about 1 % a week, with little spread.
    let before = [0.010, 0.011, 0.009, 0.012, 0.010, 0.008, 0.011, 0.010, 0.009, 0.010]

    func testAClearMissIsFlaggedAndMovesThePriorByTheShrinkageRule() {
        let during = [-0.004, -0.003, -0.005, -0.004, -0.002, -0.005, -0.003, -0.004]
        let review = ModelLearning.review(block: block([strengthOutlook]),
                                          actual: .init(goalValues: ["s": 97],
                                                        samples: [.init(parameter: .strengthGainPerWeek,
                                                                        before: before, during: during)]))
        let goal = review.goals[0]
        XCTAssertEqual(goal.placement, .worse)
        XCTAssertEqual(goal.restsOn, .strengthGainPerWeek)
        XCTAssertTrue(goal.clear)

        let a = review.adjustments[0]
        XCTAssertEqual(a.verdict, .clearlyLower)
        XCTAssertLessThan(a.pValue!, SignificanceRule.fdrQ)
        let s = a.suggestion!
        // 8 observations against a prior of 10: weight 8 / 18 on the block, the rest on the prior.
        let expected = StudioEstimate.shrunk(personal: ModelLearning.mean(during), observations: 8,
                                             prior: ModelLearning.mean(before), priorStrength: 10,
                                             spread: ModelLearning.standardDeviation(during, mean: ModelLearning.mean(during)))
        XCTAssertEqual(s, expected)
        XCTAssertLessThan(s.value, ModelLearning.mean(before))
        XCTAssertGreaterThan(s.value, ModelLearning.mean(during))
        XCTAssertTrue(review.findings.contains { $0.code == .strengthGainSlower })
        XCTAssertTrue(review.findings.contains { $0.code == .goalWorseThanBand && $0.values["clear"] == "1" })
    }

    func testANoisyMissIsNotCalledClear() {
        let during = [0.040, -0.030, 0.035, -0.035, 0.030, -0.025, 0.020, -0.030]
        let review = ModelLearning.review(block: block([strengthOutlook]),
                                          actual: .init(goalValues: ["s": 97],
                                                        samples: [.init(parameter: .strengthGainPerWeek,
                                                                        before: before, during: during)]))
        XCTAssertEqual(review.goals[0].placement, .worse)
        XCTAssertFalse(review.goals[0].clear)
        XCTAssertEqual(review.adjustments[0].verdict, .unclear)
        XCTAssertNil(review.adjustments[0].suggestion)
        XCTAssertTrue(review.findings.contains { $0.code == .stillUnclear })
        XCTAssertFalse(review.findings.contains { $0.code == .strengthGainSlower })
    }

    func testTooFewObservationsCannotDecide() {
        let review = ModelLearning.review(block: block([]),
                                          actual: .init(samples: [.init(parameter: .adherence, before: before,
                                                                        during: [0, 0, 0])]))
        XCTAssertEqual(review.adjustments[0].verdict, .notEnough)
        XCTAssertEqual(review.findings.map(\.code), [.needsMoreData])
    }

    func testTheReviewIsOneFamilyForTheSignificanceRule() {
        // Many unrelated parameters in one review: each p is corrected against all of them together.
        let flat = Array(repeating: 1.0, count: 8).enumerated().map { $0.element + Double($0.offset % 3) * 0.1 }
        let shifted = flat.map { $0 + 0.07 }
        let samples = (0..<6).map { ModelLearning.Samples(parameter: .recoveryHours, qualifier: "k\($0)",
                                                          before: flat, during: shifted) }
        let review = ModelLearning.review(block: block([]), actual: .init(samples: samples))
        let pValues = review.adjustments.map { $0.pValue! }
        let expected = SignificanceRule.clear(pValues: pValues, pairs: Array(repeating: 8, count: 6),
                                              minimum: BehaviorInsights.minGroupForSignificance)
        XCTAssertEqual(review.adjustments.map { $0.verdict != .unclear && $0.verdict != .notEnough }, expected)
    }

    func testRaceTimeIsBetterWhenFasterAndInsideTheBandIsInside() {
        let race = StudioGoalOutlook(goalId: "r", measure: .raceTimeS, now: 3000,
                                     expected: StudioEstimate(value: 3000, low: 2900, high: 3100, basis: .personal,
                                                              observations: 4), coverage: 1)
        let faster = ModelLearning.review(block: block([race]), actual: .init(goalValues: ["r": 2850]))
        XCTAssertEqual(faster.goals[0].placement, .better)
        XCTAssertFalse(faster.goals[0].clear)
        let inside = ModelLearning.review(block: block([race]), actual: .init(goalValues: ["r": 3050]))
        XCTAssertEqual(inside.goals[0].placement, .inside)
        XCTAssertEqual(inside.findings.map(\.code), [.goalInsideBand])
        let none = ModelLearning.review(block: block([race]), actual: .init())
        XCTAssertEqual(none.goals[0].placement, .notMeasured)
        let noBand = StudioGoalOutlook(goalId: "r", measure: .raceTimeS, now: nil, expected: nil, coverage: 0)
        XCTAssertEqual(ModelLearning.review(block: block([noBand]), actual: .init(goalValues: ["r": 2850]))
            .goals[0].placement, .noPrediction)
    }

    func testPlannedAgainstDoneLoadOverTheBlock() {
        let p = StudioPlan(title: "t", goals: StudioGoalStack([]), availability: StudioAvailability(days: []),
                           setup: StudioSetup(), startDay: "2027-01-04",
                           phases: [StudioPhase(kind: .base, weeks: 4, template: [
                               StudioSession(family: .running, effort: .easy, title: "", weekday: .monday, minutes: 60,
                                             content: .endurance(StudioEndurance(steps: [])))])],
                           createdAt: 0)
        let profile = AthleteProfile(maxHeartRate: StudioEstimate(value: 190, basis: .measured),
                                     restingHeartRate: StudioEstimate(value: 60, basis: .measured),
                                     computedFor: "2027-01-04", sex: .male)
        let forecast = PlanSimulation.run(plan: p, profile: profile, history: [], from: "2027-01-04")
        let planned = forecast.days.reduce(0) { $0 + $1.load }
        let done = (0..<28).map { k in
            TrainingLoadEngine.DailyLoad(day: StudioDay.add("2027-01-04", k), load: k % 7 == 0 && k < 14 ? planned / 4 : 0)
        }
        let review = ModelLearning.review(block: .init(forecast: forecast, startDay: "2027-01-04", endDay: "2027-01-31"),
                                          actual: .init(dailyLoad: done))
        XCTAssertEqual(review.load?.planned ?? 0, planned, accuracy: 1e-9)
        XCTAssertEqual(review.load?.keptShare ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(review.load?.blockDays, 28)
        XCTAssertEqual(review.load?.observedDays, 28)
    }
}
