import XCTest
@testable import StrandCore
import StrandTraining

/// Nutrition per goal and the weight benefits (round 2 C.P3.3, C.P3.4).
final class StudioNutritionTests: XCTestCase {

    private func ride(_ minutes: Int) -> StudioSession {
        StudioSession(id: "r\(minutes)", family: .cycling, effort: .easy, title: "Ride", weekday: .monday,
                      minutes: minutes, content: .endurance(StudioEndurance(steps: [])))
    }

    func testCarbBandsAtTheirEdges() {
        XCTAssertEqual(StudioNutrition.carbRange(trainingMinutes: 44), 3...5)
        XCTAssertEqual(StudioNutrition.carbRange(trainingMinutes: 45), 5...7)
        XCTAssertEqual(StudioNutrition.carbRange(trainingMinutes: 90), 6...10)
        XCTAssertEqual(StudioNutrition.carbRange(trainingMinutes: 240), 8...12)
        XCTAssertNil(StudioNutrition.duringSession(minutes: 59))
        XCTAssertEqual(StudioNutrition.duringSession(minutes: 60), 30...60)
        XCTAssertEqual(StudioNutrition.duringSession(minutes: 150), 30...90)
    }

    func testOneLinePerSessionInPriorityOrder() {
        let lift = StudioSession(id: "l", family: .strength, effort: .hard, title: "Lift", weekday: .monday, minutes: 45,
                                 content: .strength(StudioStrength(exercises: [])))
        XCTAssertEqual(StudioNutrition.sessionLine(ride(120), tomorrow: [ride(100)], raceIn: 2, raceMinutes: 180,
                                                   lowEnergy: true), .lowEnergy)
        XCTAssertEqual(StudioNutrition.sessionLine(ride(120), tomorrow: [ride(100)], raceIn: 2, raceMinutes: 180,
                                                   lowEnergy: false), .raceLoading(days: 2))
        XCTAssertEqual(StudioNutrition.sessionLine(ride(120), tomorrow: [ride(100)], raceIn: 2, raceMinutes: 60,
                                                   lowEnergy: false), .longTomorrow)
        XCTAssertEqual(StudioNutrition.sessionLine(ride(70), tomorrow: [], raceIn: nil, raceMinutes: nil,
                                                   lowEnergy: false), .fuelOnTheWay(30...60))
        XCTAssertEqual(StudioNutrition.sessionLine(lift, tomorrow: [], raceIn: nil, raceMinutes: nil, lowEnergy: false),
                       .protein)
        XCTAssertNil(StudioNutrition.sessionLine(ride(40), tomorrow: [], raceIn: nil, raceMinutes: nil, lowEnergy: false))
    }

    func testProteinDaysCountOnlyCompleteLogs() {
        let r = StudioNutrition.proteinDays(protein: ["a": 150, "b": 100, "c": 160, "d": 200], targetG: 150,
                                            completeDays: ["a", "b", "c"])
        XCTAssertEqual(r.reached, 2)
        XCTAssertEqual(r.of, 3)
    }

    func testBenefitsInStages() {
        XCTAssertEqual(StudioNutrition.benefits(startKg: 84, trendKg: 83.5, motives: []), [.fivePercentAt(kg: 79.8)])
        XCTAssertEqual(StudioNutrition.benefits(startKg: 84, trendKg: 76, motives: [.breathingPauses]),
                       [.fivePercentReached, .knees(lostKg: 8, perStepKg: 32), .breathingPauses])
    }

    func testThePlateauWeekMatchesAHandComputedForecast() {
        // Weeks 1-4 lose 0.8 kg each (mean 0.8); week 6 loses 0.35, under half: the plateau is week 6.
        let weekly = [90, 89.2, 88.4, 87.6, 86.8, 86.3, 85.95, 85.6]
        XCTAssertEqual(StudioNutrition.plateauWeek(weekly: weekly, targetKg: 80), 6)
        XCTAssertNil(StudioNutrition.plateauWeek(weekly: weekly, targetKg: 86.5), "goal reached first")
        XCTAssertNil(StudioNutrition.plateauWeek(weekly: [90, 90, 90, 90, 90, 90], targetKg: nil))
    }
}
