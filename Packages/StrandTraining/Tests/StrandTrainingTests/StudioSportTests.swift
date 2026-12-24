import XCTest
@testable import StrandTraining

/// Round-2 plan E slices 4 and 5: match days, the season, the sport list and what each sport's support work leans on.
final class StudioSportTests: XCTestCase {
    private let start = PlanSolverTests.start

    private func persona(_ id: String) -> StudioRequest {
        StudioPersonaBankTests.personas.first { $0.id == id }!.request
    }

    private func context(_ r: StudioRequest) -> ValidationContext {
        ValidationContext(catalogue: PlanSolverTests.library, limits: r.limits, spared: r.setup.spare,
                          profile: r.profile, today: r.today)
    }

    // MARK: Match days (4a)

    func testSportDaysWithoutMatchesCarryNoMatchReason() {
        var a = StudioAvailability(days: [])
        a.setSportDays([.tuesday, .saturday], minutes: 90, title: "Football", goalId: "f")
        XCTAssertTrue(a.allMatchDays.isEmpty)
        a.setSportDays([.tuesday, .saturday], minutes: 90, title: "Football", goalId: "f", matchDays: [.saturday, .monday])
        XCTAssertEqual(a.matchDays("f"), [.saturday], "a match day must be a played day")
        XCTAssertEqual(a.allMatchDays, [.saturday])
    }

    func testTheDaysAroundAMatchStayLightWhenTimeAllows() {
        let r = persona("footballSeason")
        for c in PlanSolver.solve(r, catalog: PlanSolverTests.library) {
            for w in 0..<c.plan.totalWeeks {
                for s in c.plan.week(w) where [.friday, .sunday].contains(s.weekday) {
                    XCTAssertTrue(StudioMatchRule.fitsNextToMatch(s), "\(c.strategy) week \(w + 1): \(s.title)")
                }
            }
            let codes = PlanAudit.audit(c.plan, context: context(r)).findings.map(\.code)
            XCTAssertFalse(codes.contains(.matchEveTooHard), "\(c.strategy)")
            XCTAssertFalse(codes.contains(.matchRecoveryShort), "\(c.strategy)")
        }
    }

    func testAHeavySessionBeforeAMatchIsNamed() throws {
        let r = persona("footballSeason")
        var plan = try XCTUnwrap(PlanSolver.solve(r, catalog: PlanSolverTests.library).first).plan
        let heavy = StudioSession(id: "eve", family: .running, effort: .threshold, title: "Tempo", weekday: .friday,
                                  minutes: 45, isKey: true,
                                  content: .endurance(StudioEndurance(steps: [
                                      StudioStep(role: .work, length: .seconds(45 * 60), target: .effort(.threshold)),
                                  ])))
        plan.phases[0].template.append(heavy)
        let codes = PlanAudit.audit(plan, context: context(r)).findings.map(\.code)
        XCTAssertTrue(codes.contains(.matchEveTooHard))
        XCTAssertFalse(StudioMatchRule.fitsNextToMatch(heavy))
        XCTAssertTrue(StudioMatchRule.fitsNextToMatch(family: .running, effort: .easy, minutes: 30, isStrength: false))
        XCTAssertFalse(StudioMatchRule.fitsNextToMatch(family: .running, effort: .easy, minutes: 31, isStrength: false))
        XCTAssertFalse(StudioMatchRule.fitsNextToMatch(family: .strength, effort: .easy, minutes: 10, isStrength: true))
        XCTAssertTrue(StudioMatchRule.fitsNextToMatch(family: .mobility, effort: .recovery, minutes: 20, isStrength: false))
    }

    // MARK: Season (4b)

    func testSeasonPartsLineUpWithTheDates() {
        let goal = StudioGoal(kind: .sport, sport: .football, seasonStart: StudioDay.add(start, 56),
                              seasonEnd: StudioDay.add(start, 56 + 200))
        let shapes = Periodization.seasonShapes(goal: goal, today: start, total: 12, every: 4)
        XCTAssertEqual(shapes.map(\.season), [.offSeason, .preSeason, .inSeason])
        XCTAssertEqual(shapes.map(\.weeks), [2, 6, 4])
        XCTAssertEqual(shapes.map(\.kind), [.base, .build, .maintenance])

        let over = StudioGoal(kind: .sport, sport: .football, seasonStart: StudioDay.add(start, -200),
                              seasonEnd: StudioDay.add(start, -10))
        let after = Periodization.seasonShapes(goal: over, today: start, total: 12, every: 4)
        XCTAssertEqual(after.map(\.kind), [.recovery, .base])
        XCTAssertEqual(after.map(\.weeks), [2, 10])

        let inside = StudioGoal(kind: .sport, sport: .football, seasonStart: StudioDay.add(start, -30),
                                seasonEnd: StudioDay.add(start, 27))
        let now = Periodization.seasonShapes(goal: inside, today: start, total: 12, every: 4)
        XCTAssertEqual(now.map(\.season), [.inSeason, .offSeason, .offSeason])
        XCTAssertEqual(now.map(\.weeks), [4, 2, 6])
    }

    func testInSeasonHoldsOneStrengthSessionAWeek() {
        let r = persona("footballSeason")
        for c in PlanSolver.solve(r, catalog: PlanSolverTests.library) {
            XCTAssertEqual(c.plan.phases.compactMap(\.season), [.offSeason, .preSeason, .inSeason], "\(c.strategy)")
            for phase in c.plan.phases where phase.season == .inSeason {
                let strength = phase.template.filter { if case .strength = $0.content { return true }; return false }
                XCTAssertLessThanOrEqual(strength.count, 1, "\(c.strategy)")
            }
        }
    }

    func testOldGoalsDecodeWithoutSeasonOrMatches() throws {
        let json = #"{"id":"f","kind":"sport","sport":"football","lifts":[],"regions":[]}"#
        let goal = try JSONDecoder().decode(StudioGoal.self, from: Data(json.utf8))
        XCTAssertNil(goal.seasonStart)
        XCTAssertNil(goal.seasonEnd)
        XCTAssertEqual(goal.sport, .football)
        let request = StudioRequest(goals: StudioGoalStack([goal]), availability: StudioPersonaBankTests.days([(.monday, 45)]),
                                    setup: StudioSetup(), profile: AthleteProfile(computedFor: start), limits: .init(),
                                    startDay: start, today: start, openEndedWeeks: 12)
        XCTAssertTrue(Periodization.season(request: request).allSatisfy { $0.season == nil })
    }

    // MARK: Sport profiles (4c, 5)

    func testEveryProfileExerciseIsInTheCatalogue() {
        let ids = Set(PlanSolverTests.library.map(\.id))
        let drills = Set(SolverContent.mobilityKeys + SolverContent.balanceKeys + StudioSports.sportDrillKeys)
        for sport in StudioGoal.Sport.allCases {
            guard let p = StudioSports.profile(sport) else {
                XCTAssertEqual(sport, .other)
                continue
            }
            for id in p.exercises { XCTAssertTrue(ids.contains(id), "\(sport): \(id)") }
            XCTAssertEqual(p.drills.count, 6, "\(sport)")
            for key in p.drills { XCTAssertTrue(drills.contains(key), "\(sport): \(key)") }
        }
    }

    func testAClimbingPlanPullsAndGripsEveryStrengthWeek() {
        let r = persona("climber")
        let pulls: Set<String> = ["exdb:0651", "exdb:1326"]
        let grip: Set<String> = ["exdb:2133", "exdb:1016"]
        for c in PlanSolver.solve(r, catalog: PlanSolverTests.library) {
            for w in 0..<c.plan.totalWeeks {
                let ids = c.plan.week(w).flatMap { s -> [String] in
                    if case .strength(let st) = s.content { return st.exercises.map(\.exerciseId) }
                    return []
                }
                guard !ids.isEmpty else { continue }
                XCTAssertFalse(pulls.isDisjoint(with: ids), "\(c.strategy) week \(w + 1)")
                XCTAssertFalse(grip.isDisjoint(with: ids), "\(c.strategy) week \(w + 1)")
            }
        }
    }

    func testSportWorkIsMarkedAndNeverAddsLegsOnAnUpperDay() {
        let r = persona("footballer")
        let byId = Dictionary(PlanSolverTests.library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for c in PlanSolver.solve(r, catalog: PlanSolverTests.library) {
            for s in c.plan.phases.flatMap(\.template) {
                guard case .strength(let st) = s.content else { continue }
                let sport = st.exercises.filter { $0.why?.contains(.sport("football")) ?? false }
                XCTAssertEqual(!sport.isEmpty, s.reasons.contains(.sportSupport))
                if s.title == "Upper" {
                    XCTAssertFalse(sport.contains { byId[$0.exerciseId].map(StudioSports.loadsLegs) ?? false })
                }
            }
        }
    }

    func testAHikerHikesLongOnTheWeekend() {
        let r = persona("hiker")
        let c = PlanSolver.solve(r, catalog: PlanSolverTests.library)[0]
        let long = c.plan.week(0).filter { $0.family == .hiking && $0.reasons.contains(.keyLongSession) }
        XCTAssertEqual(long.count, 1)
    }

    func testSportDrillsReplaceTheGeneralSix() {
        let s = SolverContent.mobility(id: "m", weekday: .monday, minutes: 10, serves: [], primaryId: nil,
                                       sportDrills: StudioSports.profile(.climbing)!.drills)
        guard case .mobility(let drills) = s.content else { return XCTFail() }
        XCTAssertEqual(drills.compactMap(\.key), StudioSports.profile(.climbing)!.drills)
        XCTAssertTrue(s.reasons.contains(.sportSupport))
    }
}
