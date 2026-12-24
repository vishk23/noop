import XCTest
@testable import StrandTraining

/// The owner's three Studio decisions of 2026-12-10 (S23): strength is offered once rather than planned or left out
/// silently, running and riding mix without a warning, and a sport goal's played days are fixed sessions the plan
/// builds around.
final class StudioOffersTests: XCTestCase {

    private let week = StudioAvailability(days: [
        .init(weekday: .monday, minutes: 60), .init(weekday: .tuesday, minutes: 60), .init(weekday: .wednesday, minutes: 60),
        .init(weekday: .thursday, minutes: 60), .init(weekday: .saturday, minutes: 90),
    ])

    private func balanced(_ stack: StudioGoalStack, _ setup: StudioSetup,
                          availability: StudioAvailability? = nil) throws -> StudioPlan {
        let request = StudioRequest(goals: stack, availability: availability ?? week, setup: setup,
                                    periodization: .automatic,
                                    profile: AthleteProfile(experience: .intermediate, computedFor: PlanSolverTests.start),
                                    startDay: PlanSolverTests.start, today: PlanSolverTests.start, openEndedWeeks: 8)
        return try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library)
            .first { $0.strategy == .balanced }).plan
    }

    private func strengthCount(_ plan: StudioPlan) -> Int {
        plan.week(0).filter { $0.family.isStrength }.count
    }

    func testStrengthIsOfferedOnlyWhenNoGoalPlansIt() {
        XCTAssertFalse(StudioSetup.offersStrength(StudioGoalStack([])))
        XCTAssertTrue(StudioSetup.offersStrength(StudioGoalStack([StudioGoal(kind: .endurance, family: .running)])))
        XCTAssertFalse(StudioSetup.offersStrength(StudioGoalStack([StudioGoal(kind: .endurance), StudioGoal(kind: .muscle)])))
        XCTAssertFalse(StudioSetup.offersStrength(StudioGoalStack([StudioGoal(kind: .maintain)])))
    }

    func testANoToStrengthGivesAnEndurancePlanAndAYesKeepsTwoStrengthDays() throws {
        let stack = StudioGoalStack([StudioGoal(id: "e", kind: .endurance, family: .running),
                                     StudioGoal(id: "h", kind: .health)])
        let no = try balanced(stack, StudioSetup(experience: .intermediate, addsStrength: false))
        XCTAssertEqual(strengthCount(no), 0)
        let yes = try balanced(stack, StudioSetup(experience: .intermediate, addsStrength: true))
        XCTAssertEqual(Set(yes.week(0).filter { $0.family.isStrength }.map(\.weekday)).count, 2)
        // A goal that wants strength itself keeps it whatever the answer says.
        let lifting = StudioGoalStack([StudioGoal(id: "s", kind: .strength), StudioGoal(id: "e", kind: .endurance)])
        XCTAssertGreaterThan(strengthCount(try balanced(lifting, StudioSetup(experience: .intermediate, addsStrength: false))), 0)
    }

    func testRunningAndRidingWithoutARaceAreNoConflictAndBothArePlanned() throws {
        let stack = StudioGoalStack([StudioGoal(id: "run", kind: .endurance, family: .running),
                                     StudioGoal(id: "ride", kind: .endurance, family: .cycling)])
        XCTAssertFalse(stack.intrinsicConflicts().contains { $0.code == .twoEnduranceSports })
        let plan = try balanced(stack, StudioSetup(experience: .intermediate, addsStrength: false))
        let families = Set(plan.week(0).map(\.family))
        XCTAssertTrue(families.contains(.running))
        XCTAssertTrue(families.contains(.cycling))
        // A race in one sport still says the other takes from it.
        let racing = StudioGoalStack([StudioGoal(kind: .race, dueDay: "2027-04-01", family: .running, distanceM: 10_000),
                                      StudioGoal(kind: .endurance, family: .cycling)])
        XCTAssertTrue(racing.intrinsicConflicts().contains { $0.code == .twoEnduranceSports })
    }

    func testRunningAndCyclingAreEqualTilesUpFront() {
        let front = StudioGoal.tiles.prefix(3).map(\.family)
        XCTAssertEqual(front, [nil, .running, .cycling])
        XCTAssertEqual(Set(StudioGoal.tiles.map(\.kind)), Set(StudioGoal.Kind.allCases))
        let ride = StudioGoal.tiles[2]
        XCTAssertTrue(ride.matches(StudioGoal(kind: .endurance, family: .cycling)))
        XCTAssertFalse(ride.matches(StudioGoal(kind: .endurance)))
        XCTAssertTrue(StudioGoal.tiles[1].matches(StudioGoal(kind: .endurance)))
        XCTAssertTrue(ride.toggles)
        XCTAssertFalse(StudioGoal.tiles[0].toggles)
    }

    func testASportGoalsPlayedDaysStandInThePlan() throws {
        var availability = week
        availability.setSportDays([.tuesday, .thursday], minutes: 90, title: "Football", goalId: "f")
        XCTAssertEqual(availability.sportSessions("f").map(\.weekday), [.tuesday, .thursday])
        let plan = try balanced(StudioGoalStack([StudioGoal(id: "f", kind: .sport, sport: .football)]),
                                StudioSetup(experience: .intermediate), availability: availability)
        let played = plan.week(0).filter { if case .fixed = $0.content { return true } else { return false } }
        XCTAssertEqual(Set(played.map(\.weekday)), [.tuesday, .thursday])
        // Setting the days again replaces them; none removes them, other fixed sessions stay.
        availability.fixed.append(StudioSession(id: "club", family: .running, effort: .easy, title: "Club run",
                                                weekday: .monday, minutes: 45, content: .fixed))
        availability.setSportDays([.wednesday], minutes: 60, title: "Football", goalId: "f")
        XCTAssertEqual(availability.sportSessions("f").map(\.weekday), [.wednesday])
        availability.setSportDays([], minutes: 60, title: "Football", goalId: "f")
        XCTAssertEqual(availability.fixed.map(\.id), ["club"])
    }

    func testTheSportsPlayedDaysCountTowardItsGoal() throws {
        let stack = StudioGoalStack([StudioGoal(id: "f", kind: .sport, sport: .football)])
        let setup = StudioSetup(experience: .intermediate, addsStrength: false)
        var played = week
        played.setSportDays([.tuesday, .thursday], minutes: 90, title: "Football", goalId: "f")
        func coverage(_ availability: StudioAvailability) throws -> Double {
            let plan = try balanced(stack, setup, availability: availability)
            let context = ValidationContext(catalogue: PlanSolverTests.library, today: plan.startDay)
            return try XCTUnwrap(PlanAudit.audit(plan, context: context).goalCoverage["f"])
        }
        // Without its days the sport is not in the week, so at most half the goal is met; with them it is.
        XCTAssertLessThanOrEqual(try coverage(week), 0.5)
        XCTAssertGreaterThan(try coverage(played), 0.9)
    }

    // MARK: Found in the outside review of 2026-12-10

    func testARideGoalShowsNoRunningSpeed() throws {
        var profile = AthleteProfile(experience: .intermediate, computedFor: PlanSolverTests.start)
        profile.criticalSpeed = StudioEstimate(value: 3.6, low: 3.4, high: 3.8, basis: .personal, observations: 6)
        let request = StudioRequest(goals: StudioGoalStack([StudioGoal(id: "r", kind: .endurance, family: .cycling),
                                                            StudioGoal(id: "l", kind: .endurance, family: .running)]),
                                    availability: week, setup: StudioSetup(experience: .intermediate),
                                    periodization: .automatic, profile: profile, startDay: PlanSolverTests.start,
                                    today: PlanSolverTests.start, openEndedWeeks: 8)
        let outlooks = try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library).first).outlooks
        let ride = try XCTUnwrap(outlooks.first { $0.goalId == "r" })
        XCTAssertNotEqual(ride.measure, .criticalSpeed)
        XCTAssertNil(ride.now)
        XCTAssertEqual(outlooks.first { $0.goalId == "l" }?.measure, .criticalSpeed)
    }

    func testNoHeavyLegsTheDayBeforeAMatch() throws {
        var availability = week
        availability.setSportDays([.saturday], minutes: 90, title: "Football", goalId: "f")
        let plan = try balanced(StudioGoalStack([StudioGoal(id: "f", kind: .sport, sport: .football)]),
                                StudioSetup(experience: .intermediate, addsStrength: true), availability: availability)
        let legs = plan.week(0).filter { PlanSolverTests.isStrength($0) && PlanSolverTests.loadsLegs($0) }
        // Full-body days load the legs, so none lands in the 48 hours before the match (Thursday, Friday).
        XCTAssertFalse(legs.contains { [.thursday, .friday, .saturday].contains($0.weekday) },
                       "heavy legs before a match: \(legs.map(\.weekday))")
        XCTAssertEqual(plan.week(0).filter(PlanSolverTests.isStrength).count, StudioConstants.whoStrengthDays)
    }

    func testAHardClubTrainingOfAnyFamilyIsAKeyDay() throws {
        var availability = week
        availability.fixed.append(StudioSession(id: "club", family: .other, effort: .hard, title: "Club training",
                                                weekday: .saturday, minutes: 90, content: .fixed))
        let plan = try balanced(StudioGoalStack([StudioGoal(id: "h", kind: .health)]),
                                StudioSetup(experience: .intermediate, addsStrength: true), availability: availability)
        let legs = plan.week(0).filter { PlanSolverTests.isStrength($0) && PlanSolverTests.loadsLegs($0) }
        XCTAssertFalse(legs.contains { [.thursday, .friday, .saturday].contains($0.weekday) },
                       "heavy legs before a hard club training: \(legs.map(\.weekday))")
    }
}
