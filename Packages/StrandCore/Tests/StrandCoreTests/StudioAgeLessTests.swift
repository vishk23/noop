import XCTest
import StrandAnalytics
import StrandTraining
@testable import StrandCore

// Analysis migration required: no. Tests of a computation on read.

final class StudioAgeLessTests: XCTestCase {

    let start = "2027-01-04"

    func profile() -> AthleteProfile {
        AthleteProfile(maxHeartRate: StudioEstimate(value: 190, basis: .measured),
                       restingHeartRate: StudioEstimate(value: 60, basis: .measured), computedFor: start, sex: .male)
    }

    func run(_ weekday: TrainingWeekday, _ minutes: Int, _ effort: StudioEffort,
             family: PlannedDay.Family = .running, reasons: [StudioReason] = []) -> StudioSession {
        StudioSession(family: family, effort: effort, title: "", weekday: weekday, minutes: minutes,
                      content: .endurance(StudioEndurance(steps: [])), reasons: reasons)
    }

    func lift(_ weekday: TrainingWeekday, _ minutes: Int) -> StudioSession {
        StudioSession(family: .strength, effort: .hard, title: "", weekday: weekday, minutes: minutes,
                      content: .strength(StudioStrength(exercises: [])))
    }

    func plan(_ template: [StudioSession], weeks: Int = 2) -> StudioPlan {
        StudioPlan(title: "t", goals: StudioGoalStack([]), availability: StudioAvailability(days: []),
                   setup: StudioSetup(), startDay: start,
                   phases: [StudioPhase(kind: .base, weeks: weeks, template: template)], createdAt: 0)
    }

    func testTheDoseReadsEasyHardStrengthAndTheWearersOwnSessionsAndLeavesOutTheRace() {
        // Zone 2's middle (65 % of 190) sits at 49 % of the reserve, zone 5's at 93 %.
        let sport = StudioSession(family: .other, effort: .hard, title: "Football", weekday: .saturday, minutes: 90,
                                  content: .fixed)
        let p = plan([run(.monday, 50, .easy), run(.wednesday, 20, .hard), lift(.thursday, 45), sport,
                      run(.sunday, 30, .easy, family: .cycling), run(.friday, 120, .hard, reasons: [.raceDay])])
        let dose = StudioAgeLess.dose(plan: p, profile: profile())
        // Football (hard, 90 minutes): a quarter hard, the rest moderate, as the measured start would have counted it.
        XCTAssertEqual(dose.zone13, 80 + 67.5, accuracy: 0.01, "an easy ride counts like an easy run")
        XCTAssertEqual(dose.zone45, 20 + 22.5, accuracy: 0.01, "the race day is left out")
        XCTAssertEqual(dose.strength, 45, accuracy: 0.01)
        let club = StudioSession(family: .other, effort: .steady, title: "Club", weekday: .tuesday, minutes: 60,
                                 content: .fixed)
        let steady = StudioAgeLess.dose(plan: plan([club]), profile: profile())
        XCTAssertEqual(steady.zone13, 60, accuracy: 0.01, "a steady session of the wearer's counts as moderate")
        XCTAssertEqual(steady.zone45, 0, accuracy: 0.01)
    }

    func testTheGainIsTheSumOfTheThreeMeasures() throws {
        let measured = HealthspanEngine.Inputs(age: 40, sex: .male, sleepHours: 7, dailySteps: 6000,
                                               zone13MinPerWeek: 60, zone45MinPerWeek: 0, strengthMinPerWeek: 0,
                                               restingHR: 62)
        let p = plan([run(.monday, 60, .easy), run(.wednesday, 90, .easy), run(.friday, 20, .hard), lift(.tuesday, 60)])
        let gain = try XCTUnwrap(StudioAgeLess.gain(plan: p, profile: profile(), measured: measured, age: 40, sex: .male))
        XCTAssertEqual(gain.level, .measured)
        let single = [(HealthspanEngine.Component.zone13, 150.0), (.zone45, 20.0), (.strength, 60.0)]
            .compactMap { HealthspanEngine.years(changing: [$0.0: $0.1], from: measured) }.reduce(0, +)
        XCTAssertEqual(gain.years, (single * 10).rounded() / 10, accuracy: 0.001)
        XCTAssertLessThan(gain.years, 0, "more training than now reads younger")
        XCTAssertEqual(gain.before, StudioAgeLess.Dose(zone13: 60, zone45: 0, strength: 0))
    }

    func testAPlanBelowTodaysTrainingReadsOlderAndAMissingMeasureStartsFromItsTarget() throws {
        let measured = HealthspanEngine.Inputs(age: 40, sex: .female, zone13MinPerWeek: 300, zone45MinPerWeek: 40)
        let p = plan([run(.monday, 40, .easy)])
        let gain = try XCTUnwrap(StudioAgeLess.gain(plan: p, profile: profile(), measured: measured, age: 40, sex: .female))
        XCTAssertGreaterThan(gain.years, 0)
        XCTAssertEqual(gain.before.strength, HealthspanEngine.target(.strength, age: 40, sex: .female))
    }

    func testFromTheTypicalStartASmallPlanStillCountsAndNoAgeGivesNothing() throws {
        let p = plan([run(.monday, 60, .easy), run(.thursday, 60, .easy), run(.saturday, 15, .hard),
                      lift(.tuesday, 30), lift(.friday, 30)])
        let gain = try XCTUnwrap(StudioAgeLess.gain(plan: p, profile: profile(), measured: nil, age: 40, sex: .male))
        XCTAssertEqual(gain.level, .typical)
        XCTAssertLessThan(gain.years, 0, "above the recommended amount in every measure")
        let fromAnswers = try XCTUnwrap(StudioAgeLess.gain(
            plan: p, profile: profile(), measured: nil,
            answers: .init(trainingMinutesPerWeek: 30, breathless: .none), age: 40, sex: .male))
        XCTAssertEqual(fromAnswers.level, .yours)
        XCTAssertLessThan(fromAnswers.years, gain.years, "from little training the same plan gains more")
        XCTAssertFalse(gain.isAboutTheSame)
        XCTAssertNil(StudioAgeLess.gain(plan: p, profile: profile(), measured: nil, age: 0, sex: .male))
        let same = try XCTUnwrap(StudioAgeLess.gain(plan: plan([run(.monday, 100, .easy), run(.friday, 10, .hard),
                                                                lift(.tuesday, 40)]),
                                                    profile: profile(), measured: nil, age: 40, sex: .male))
        XCTAssertTrue(same.isAboutTheSame, "the recommended amount itself changes nothing")
    }

    func testAWeekLikeTheRecentWindowKeepsThePaceAndHardMinutesLowerIt() throws {
        let window = HealthspanEngine.Inputs(age: 45, sex: .male, sleepHours: 7, dailySteps: 7000,
                                             zone13MinPerWeek: 120, zone45MinPerWeek: 10, strengthMinPerWeek: 30,
                                             restingHR: 60)
        var recent = window
        recent.zone13MinPerWeek = 100
        let same = try XCTUnwrap(StudioAgeLess.weekPace(window: window, recent: recent, zone13: 100, zone45: 10,
                                                        strength: nil))
        XCTAssertEqual(same.now, same.withWeek)
        let harder = try XCTUnwrap(StudioAgeLess.weekPace(window: window, recent: recent, zone13: 100, zone45: 60,
                                                          strength: nil))
        XCTAssertLessThan(harder.withWeek, harder.now)
        XCTAssertNil(StudioAgeLess.weekPace(window: window, recent: recent, zone13: nil, zone45: nil, strength: nil))
    }

    func testAnswersGiveTheirOwnLevelAndTheCountdownNamesWhatIsMissing() {
        let answers = StudioAgeLess.Answers(trainingMinutesPerWeek: 100, breathless: .some)
        let inputs = answers.inputs(age: 40, sex: .female)
        XCTAssertEqual(inputs.zone13MinPerWeek ?? 0, 85, accuracy: 0.001)
        XCTAssertEqual(inputs.zone45MinPerWeek ?? 0, 15, accuracy: 0.001)
        XCTAssertNil(inputs.strengthMinPerWeek)
        XCTAssertEqual(StudioAgeLess.Answers.decode(answers.encoded()), answers)

        XCTAssertEqual(StudioAgeLess.countdown(gap: .init(nights: 7, missing: []), coveredDays: nil), .nights(23))
        XCTAssertEqual(StudioAgeLess.countdown(gap: .init(nights: 40, missing: [.dailySteps]), coveredDays: nil),
                       .needs([.dailySteps]))
        XCTAssertNil(StudioAgeLess.countdown(gap: .init(nights: 40, missing: []), coveredDays: nil))
        XCTAssertEqual(StudioAgeLess.countdown(gap: nil, coveredDays: 90), .settling)
        XCTAssertNil(StudioAgeLess.countdown(gap: nil, coveredDays: 182))
    }
}
