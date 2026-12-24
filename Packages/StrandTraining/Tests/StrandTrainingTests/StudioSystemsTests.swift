import XCTest
@testable import StrandTraining

/// The proven systems (`StudioSystems`): each one is a request the solver must turn into a plan that keeps every hard
/// rule, with the race on its day and the system's own model where it names one.
final class StudioSystemsTests: XCTestCase {

    func testIdsAreUniqueAndFindable() {
        let ids = StudioSystems.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ids { XCTAssertEqual(StudioSystems.system(id: id)?.id, id) }
        XCTAssertNil(StudioSystems.system(id: "nope"))
    }

    func testARaceSystemDatesItsRaceAtTheEndOfItsLastWeek() throws {
        let system = try XCTUnwrap(StudioSystems.system(id: "10k-12-weeks"))
        let stack = system.goalStack(startDay: PlanSolverTests.start)
        let race = try XCTUnwrap(stack.primary)
        XCTAssertEqual(race.kind, .race)
        XCTAssertEqual(race.dueDay, StudioDay.add(PlanSolverTests.start, 12 * 7 - 1))
        XCTAssertEqual(race.tier, .a)
        XCTAssertEqual(system.weeks, 12)
        // An open system keeps its goals as they are.
        let open = try XCTUnwrap(StudioSystems.system(id: "linear-full-body"))
        XCTAssertNil(open.goalStack(startDay: PlanSolverTests.start).primary?.dueDay)
    }

    /// A wearer with no runs on record who takes up the 10 km system starts from what the system presumes, so the race
    /// is planned for rather than only held on to.
    func testTheRunningASystemPresumesLiftsACoverForAColdWearer() throws {
        let system = try XCTUnwrap(StudioSystems.system(id: "10k-12-weeks"))
        let cold = AthleteProfile(experience: .beginner, computedFor: PlanSolverTests.start)
        func raceCoverage(_ setup: StudioSetup) throws -> Double {
            let request = StudioRequest(goals: system.goalStack(startDay: PlanSolverTests.start),
                                        availability: system.availability, setup: setup,
                                        periodization: system.periodization, profile: cold,
                                        startDay: PlanSolverTests.start, today: PlanSolverTests.start,
                                        openEndedWeeks: system.openEndedWeeks)
            let balanced = try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library)
                .first { $0.strategy == .balanced })
            return try XCTUnwrap(balanced.outlooks.first { $0.goalId == "race" }).coverage
        }
        let presumed = StudioSetup(experience: .beginner,
                                   statedLongestRunMinutes: system.presumedLongestRunMinutes,
                                   statedWeeklyRunMinutes: system.presumedWeeklyRunMinutes)
        XCTAssertGreaterThan(try raceCoverage(presumed), try raceCoverage(StudioSetup(experience: .beginner)))
    }

    /// A race system gives the wearer it describes enough weeks by the engine's own build rule: started from the
    /// running it presumes, its date is never "too close".
    func testNoRaceSystemIsTooShortForTheWearerItPresumes() {
        for system in StudioSystems.all where system.eventWeeks != nil {
            let presumed = StudioSetup(experience: system.experience,
                                       statedLongestRunMinutes: system.presumedLongestRunMinutes,
                                       statedWeeklyRunMinutes: system.presumedWeeklyRunMinutes)
            let cold = AthleteProfile(experience: system.experience, computedFor: PlanSolverTests.start)
            let request = StudioRequest(goals: system.goalStack(startDay: PlanSolverTests.start),
                                        availability: system.availability, setup: presumed,
                                        periodization: system.periodization,
                                        profile: presumed.effectiveProfile(cold),
                                        startDay: PlanSolverTests.start, today: PlanSolverTests.start,
                                        openEndedWeeks: system.openEndedWeeks)
            XCTAssertEqual(Periodization.dateConflicts(request: request), [], system.id)
        }
    }

    func testEverySystemSolvesIntoAPlanThatKeepsTheHardRules() throws {
        for system in StudioSystems.all {
            let request = StudioRequest(goals: system.goalStack(startDay: PlanSolverTests.start),
                                        availability: system.availability,
                                        setup: StudioSetup(experience: system.experience),
                                        periodization: system.periodization,
                                        profile: PlanSolverTests.runner(system.experience),
                                        startDay: PlanSolverTests.start, today: PlanSolverTests.start,
                                        openEndedWeeks: system.openEndedWeeks)
            let candidates = PlanSolver.solve(request, catalog: PlanSolverTests.library)
            XCTAssertEqual(candidates.count, 3, system.id)
            let balanced = try XCTUnwrap(candidates.first { $0.strategy == .balanced }, system.id)
            XCTAssertFalse(balanced.plan.week(0).isEmpty, system.id)
            if system.periodization != .automatic {
                XCTAssertEqual(balanced.plan.periodization, system.periodization, system.id)
            }
            for (index, week) in PlanSolverTests.allWeeks(balanced.plan).enumerated() {
                XCTAssertEqual(PlanSolverTests.violations(week, availability: system.availability), [],
                               "\(system.id) week \(index + 1)")
            }
            if system.eventWeeks != nil {
                XCTAssertTrue(PlanSolverTests.allWeeks(balanced.plan).joined().contains(where: \.isRace), system.id)
            }
        }
    }
}

/// The Studio's week behind (`PlanAdaptation.weekReview`): the planned days of the week against the days trained,
/// the race date setting the urgency.
final class StudioWeekReviewTests: XCTestCase {

    private func plan(_ id: String) throws -> StudioPlan {
        let system = try XCTUnwrap(StudioSystems.system(id: id))
        let request = StudioRequest(goals: system.goalStack(startDay: PlanSolverTests.start),
                                    availability: system.availability, setup: StudioSetup(experience: system.experience),
                                    periodization: system.periodization, profile: PlanSolverTests.runner(),
                                    startDay: PlanSolverTests.start, today: PlanSolverTests.start,
                                    openEndedWeeks: system.openEndedWeeks)
        return try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library).first?.plan)
    }

    func testAFullWeekOfAnOpenPlanKeepsGoingCalmly() throws {
        let p = try plan("linear-full-body")
        let days = Set(p.week(0).map(\.weekday)).count
        let review = try XCTUnwrap(PlanAdaptation.weekReview(plan: p, weekIndex: 0, doneDays: days,
                                                             today: StudioDay.add(p.startDay, 7)))
        XCTAssertEqual(review.first, .all(done: days))
        XCTAssertEqual(review.second, .keepGoing)
    }

    func testAnEmptyWeekOfAnOpenPlanOffersToFitThePlanToTheWeek() throws {
        let p = try plan("linear-full-body")
        let review = try XCTUnwrap(PlanAdaptation.weekReview(plan: p, weekIndex: 0, doneDays: 0,
                                                             today: StudioDay.add(p.startDay, 7)))
        XCTAssertEqual(review.first, .none)
        XCTAssertEqual(review.second, .fitToWeek)
    }

    func testAMissedWeekBeforeAnARaceSaysTheDateMatters() throws {
        let p = try plan("10k-12-weeks")
        let review = try XCTUnwrap(PlanAdaptation.weekReview(plan: p, weekIndex: 0, doneDays: 1,
                                                             today: StudioDay.add(p.startDay, 7)))
        XCTAssertEqual(review.second, .missedImportant(weeksLeft: 11))
        XCTAssertNil(PlanAdaptation.weekReview(plan: p, weekIndex: -1, doneDays: 0, today: p.startDay))
    }
}
