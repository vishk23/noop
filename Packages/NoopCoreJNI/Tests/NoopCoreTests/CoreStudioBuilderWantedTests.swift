import XCTest
@testable import NoopCore
import StrandTraining

/// The exercises a wearer asks for by hand while setting up a plan (`StudioSetup.wanted`).
final class CoreStudioBuilderWantedTests: XCTestCase {
    func testAnExerciseIsAskedForOnceAndTakenBack() {
        var b = StudioBuilderState()
        b.want("bench-press", true)
        b.want("bench-press", true)
        b.want("squat", true)
        XCTAssertEqual(b.setup.wanted, ["bench-press", "squat"])
        b.want("bench-press", false)
        XCTAssertEqual(b.setup.wanted, ["squat"])
        b.want("never-asked", false)
        XCTAssertEqual(b.setup.wanted, ["squat"])
    }

    /// A race of several sports asks for the usual week of each of them, and its distances stay a swim's for a swim.
    func testARaceOfSeveralSportsAsksForEachSport() {
        var b = StudioBuilderState()
        b.goals = StudioGoalStack([StudioGoal(id: "tri", kind: .race, multisport: StudioMultisport(format: .triOlympic))])
        XCTAssertEqual(Set(b.weeklySports), [.swimming, .cycling, .running])
        let swim = StudioGoal(id: "swim", kind: .race, family: .swimming, distanceM: 1_500)
        XCTAssertEqual(StudioGoalDetailLogic.distances(with: swim).map(\.1), StudioGoalDetailLogic.swimDistances)
    }

    /// A usual week is asked for per endurance sport of the goals and filled in from the recorded weeks.
    func testAUsualWeekIsAskedPerSport() {
        var b = StudioBuilderState()
        b.goals = StudioGoalStack([StudioGoal(id: "ride", kind: .race, family: .cycling), StudioGoal(id: "lift", kind: .strength),
                                   StudioGoal(id: "run", kind: .endurance, family: .running)])
        let profile = AthleteProfile(computedFor: "2026-12-23", recentMinutesPerWeek: [.cycling: 143])
        XCTAssertEqual(b.weeklySports, [.cycling, .running])
        XCTAssertEqual(b.weeklyAmount(.cycling, profile: profile), 143)
        XCTAssertTrue(b.weeklyOptions(.cycling, profile: profile).contains(143))
        XCTAssertNil(b.weeklyAmount(.running, profile: profile))

        b.stateWeekly(.cycling, 240, profile: profile, today: "2026-12-23")
        b.stateWeekly(.running, 60, profile: profile, today: "2026-12-23")
        XCTAssertEqual(b.weeklyAmount(.cycling, profile: profile), 240)
        XCTAssertEqual(b.setup.effectiveProfile(profile).weeklyMinutes(.cycling), 240)
        XCTAssertEqual(b.setup.effectiveProfile(profile).weeklyMinutes(.running), 60)

        b.stateWeekly(.cycling, 143, profile: profile, today: "2026-12-23")
        b.stateWeekly(.running, nil, profile: profile, today: "2026-12-23")
        XCTAssertNil(b.setup.statedWeeklyMinutes, "the recorded amount and none are no answer of their own")
        XCTAssertNil(b.setup.statedWeeklyOn)
    }
}
