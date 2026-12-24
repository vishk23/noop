import XCTest
@testable import StrandTraining

final class StudioPlanTests: XCTestCase {

    private func run(_ minutes: Int, effort: StudioEffort = .easy, on day: TrainingWeekday = .tuesday,
                     key: Bool = false) -> StudioSession {
        StudioSession(id: "run-\(day.rawValue)-\(minutes)", family: .running, effort: effort, title: "Run",
                      weekday: day, minutes: minutes, isKey: key,
                      content: .endurance(StudioEndurance(steps: [
                        StudioStep(id: "w", role: .warmup, length: .seconds(600), target: .effort(.recovery)),
                        StudioStep(id: "m", role: .steady, length: .seconds((minutes - 15) * 60), target: .effort(effort)),
                        StudioStep(id: "c", role: .cooldown, length: .seconds(300), target: .effort(.recovery)),
                      ])))
    }

    private func lift(on day: TrainingWeekday = .monday) -> StudioSession {
        StudioSession(id: "lift-\(day.rawValue)", family: .strength, effort: .hard, title: "Lower", weekday: day,
                      minutes: 60, content: .strength(StudioStrength(exercises: [
                        StudioExercise(id: "sq", exerciseId: "noop:barbell-back-squat", sets: [
                            StudioSet(kind: .warmup, repsMin: 5),
                            StudioSet(repsMin: 5, rir: 2), StudioSet(repsMin: 5, rir: 2), StudioSet(repsMin: 5, rir: 2),
                        ]),
                      ])))
    }

    private func plan(phases: [StudioPhase], overrides: [Int: [StudioSession]] = [:]) -> StudioPlan {
        StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "g1", kind: .endurance)]),
                   availability: StudioAvailability(days: [.init(weekday: .monday, minutes: 60)]),
                   setup: StudioSetup(), startDay: "2026-12-14", phases: phases, overrides: overrides, createdAt: 0)
    }

    // MARK: Goals

    func testSuggestedEatingFollowsTheStack() {
        let lose = StudioGoalStack([StudioGoal(id: "r", kind: .race), StudioGoal(id: "w", kind: .weightLoss)])
        XCTAssertEqual(StudioSetup.suggestedEating(lose), .lose)
        XCTAssertEqual(StudioSetup.suggestedEating(StudioGoalStack([StudioGoal(id: "m", kind: .muscle)])), .gain)
        let muscleSecond = StudioGoalStack([StudioGoal(id: "e", kind: .endurance), StudioGoal(id: "m", kind: .muscle)])
        XCTAssertEqual(StudioSetup.suggestedEating(muscleSecond), .maintain)
        XCTAssertEqual(StudioSetup.suggestedEating(StudioGoalStack([])), .maintain)
    }

    func testAnEnduranceOnlyPlanDoesNotTrainStrength() {
        let race = StudioGoalStack([StudioGoal(id: "r", kind: .race)])
        XCTAssertFalse(StudioSetup(addsStrength: false).trainsStrength(race))
        XCTAssertTrue(StudioSetup(addsStrength: true).trainsStrength(race))
        XCTAssertTrue(StudioSetup(addsStrength: false).trainsStrength(StudioGoalStack([StudioGoal(id: "s", kind: .strength)])))
    }

    func testASetupWithoutEatingDecodes() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(StudioSetup(eating: .gain))) as! [String: Any]
        XCTAssertEqual(json["eating"] as? String, "gain")
        json.removeValue(forKey: "eating")
        let old = try JSONDecoder().decode(StudioSetup.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.eating)
    }

    func testGoalStackKeepsOrderDropsDuplicatesAndCapsAtSix() {
        let goals = (0..<8).map { StudioGoal(id: "g\($0)", kind: .race) } + [StudioGoal(id: "g0", kind: .health)]
        let stack = StudioGoalStack(goals)
        XCTAssertEqual(stack.goals.map(\.id), ["g0", "g1", "g2", "g3", "g4", "g5"])
        XCTAssertEqual(stack.goals.first?.kind, .race)
    }

    func testStrengthDayNamesAreReadFromTheEngineTitlesOnly() {
        func lift(_ title: String, _ family: PlannedDay.Family = .strength) -> StudioSession {
            StudioSession(id: title, family: family, effort: .hard, title: title, weekday: .monday, minutes: 45,
                          content: .rest)
        }
        XCTAssertEqual(StudioSessionTitle.strengthDay(lift("Full body A"))?.day, .fullBody)
        XCTAssertEqual(StudioSessionTitle.strengthDay(lift("Full body A"))?.letter, "A")
        XCTAssertEqual(StudioSessionTitle.strengthDay(lift("Legs"))?.day, .legs)
        XCTAssertNil(StudioSessionTitle.strengthDay(lift("Legs"))?.letter)
        XCTAssertNil(StudioSessionTitle.strengthDay(lift("My leg day")))
        XCTAssertNil(StudioSessionTitle.strengthDay(lift("Push", .running)))
        // Every day the builder names is one the reader knows.
        for days in 2...6 {
            for template in PlanBuilder.split(days: days, emphasis: .balanced) {
                XCTAssertNotNil(StudioSessionTitle.strengthDay(lift(template.title)), template.title)
            }
        }
    }

    func testOnlyRacesEnduranceSportsAndStrengthRepeat() {
        var stack = StudioGoalStack([StudioGoal(id: "m1", kind: .mobility), StudioGoal(id: "m2", kind: .mobility)])
        XCTAssertEqual(stack.goals.map(\.id), ["m1"])
        stack.add(StudioGoal(id: "m3", kind: .mobility))
        stack.add(StudioGoal(id: "r1", kind: .race))
        stack.add(StudioGoal(id: "r2", kind: .race))
        stack.add(StudioGoal(id: "s1", kind: .strength))
        stack.add(StudioGoal(id: "s2", kind: .strength))
        // A dated lift goal can stand beside an open one (round-2 plan D.6).
        XCTAssertEqual(stack.goals.map(\.id), ["m1", "r1", "r2", "s1", "s2"])
    }

    func testWeightHalvesWithEachRankAndMoveReorders() {
        var stack = StudioGoalStack([StudioGoal(id: "a", kind: .race), StudioGoal(id: "b", kind: .strength),
                                     StudioGoal(id: "c", kind: .mobility)])
        XCTAssertEqual(stack.weight(of: "a"), 1)
        XCTAssertEqual(stack.weight(of: "c"), 0.25)
        stack.move(from: 2, to: 0)
        XCTAssertEqual(stack.primary?.id, "c")
        XCTAssertEqual(stack.rank(of: "a"), 2)
    }

    func testIntrinsicConflicts() {
        let stack = StudioGoalStack([
            StudioGoal(id: "m", kind: .muscle), StudioGoal(id: "w", kind: .weightLoss),
            StudioGoal(id: "s", kind: .strength),
            StudioGoal(id: "r1", kind: .race, dueDay: "2027-04-01", family: .running, distanceM: 42_195),
            StudioGoal(id: "r2", kind: .race, dueDay: "2027-04-20", family: .cycling, distanceM: 100_000),
        ])
        let codes = Set(stack.intrinsicConflicts().map(\.code))
        XCTAssertEqual(codes, [.muscleWhileLosing, .strengthPeakNearRace, .twoPeaksTooClose, .twoEnduranceSports])
    }

    func testAnchorEventIsTheEarliestFutureARace() {
        let stack = StudioGoalStack([
            StudioGoal(id: "h", kind: .health),
            StudioGoal(id: "b", kind: .race, dueDay: "2027-03-01", tier: .b),
            StudioGoal(id: "a", kind: .race, dueDay: "2027-05-01"),
            StudioGoal(id: "old", kind: .race, dueDay: "2026-01-01"),
        ])
        XCTAssertEqual(stack.anchorEvent(today: "2026-12-10")?.id, "a")
    }

    func testDayArithmetic() {
        XCTAssertEqual(StudioDay.days(from: "2026-12-10", to: "2027-01-10"), 31)
        XCTAssertEqual(StudioDay.weekday("2026-12-14"), .monday)
        XCTAssertEqual(StudioDay.weekday("2026-12-13"), .sunday)
    }

    // MARK: Weeks

    func testWeekReaderWalksPhasesAndOverridesWin() {
        let base = StudioPhase(id: "p1", kind: .base, weeks: 3, template: [run(40)])
        let build = StudioPhase(id: "p2", kind: .build, weeks: 2, template: [run(50, effort: .threshold)])
        let p = plan(phases: [base, build], overrides: [4: [run(20)]])
        XCTAssertEqual(p.totalWeeks, 5)
        XCTAssertEqual(p.phase(ofWeek: 3)?.phase.id, "p2")
        XCTAssertEqual(p.phase(ofWeek: 3)?.weekInPhase, 0)
        XCTAssertEqual(p.week(4).first?.minutes, 20)
        XCTAssertNil(p.phase(ofWeek: 5))
        XCTAssertEqual(p.weekIndex(of: "2026-12-21"), 1)
        XCTAssertNil(p.weekIndex(of: "2026-12-13"))
    }

    func testDatedWeekPlacesSessionsOnTheirWeekday() {
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 1, template: [run(40, on: .sunday), lift(on: .monday)])])
        let dated = p.datedWeek(0)
        XCTAssertEqual(dated.map(\.day), ["2026-12-14", "2026-12-20"])
    }

    func testTheNextSessionComesFromThisWeekOrTheNextAndSkipsRest() {
        let rest = StudioSession(id: "rest", family: .other, effort: .recovery, title: "Rest", weekday: .wednesday,
                                 minutes: 0, content: .rest)
        // Monday 2026-12-14 starts; a lift on Monday, rest on Wednesday, a run on Friday, two weeks.
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 2, template: [lift(on: .monday), rest, run(40, on: .friday)])])
        XCTAssertEqual(p.nextSession(after: "2026-12-14")?.day, "2026-12-18", "rest on Wednesday is skipped")
        XCTAssertEqual(p.nextSession(after: "2026-12-18")?.day, "2026-12-21", "into the next week")
        XCTAssertEqual(p.nextSession(after: "2026-12-10")?.day, "2026-12-14", "before the start: the first session")
        XCTAssertNil(p.nextSession(after: "2026-12-25"), "nothing after the last session")
        XCTAssertNil(p.nextSession(after: "2027-01-10"), "after the season")
    }

    /// After the morning session of a double day, the evening one comes next, not tomorrow's.
    func testNextSessionAfterASessionKeepsTheSameDaysLaterOne() {
        var morning = lift(on: .monday)
        morning.startMinute = 7 * 60
        var evening = run(30, on: .monday)
        evening.startMinute = 18 * 60
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 2, template: [morning, evening, run(40, on: .friday)])])
        XCTAssertEqual(p.nextSession(after: "2026-12-14", sessionId: morning.id)?.session.id, evening.id)
        XCTAssertEqual(p.nextSession(after: "2026-12-14", sessionId: evening.id)?.day, "2026-12-18")
        XCTAssertEqual(p.nextSession(after: "2026-12-14")?.day, "2026-12-18", "without a session: the next day")
    }

    func testSessionsOnADayLeaveRestOutAndGuidedKeepsEnduranceOnly() {
        let rest = StudioSession(id: "rest", family: .other, effort: .recovery, title: "Rest", weekday: .tuesday,
                                 minutes: 0, content: .rest)
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 2,
                                          template: [run(40), lift(on: .tuesday), rest, run(30, on: .friday)])])
        // 2026-12-15 is the first Tuesday, 2026-12-22 the second; the plan ends after 2026-12-27.
        XCTAssertEqual(Set(p.sessions(on: "2026-12-15").map(\.id)), ["run-2-40", "lift-2"])
        XCTAssertEqual(p.guidedEnduranceSessions(on: "2026-12-15").map(\.title), ["Run"])
        XCTAssertEqual(p.guidedEnduranceSessions(on: "2026-12-22").count, 1)
        XCTAssertTrue(p.sessions(on: "2026-12-16").isEmpty)
        XCTAssertTrue(p.sessions(on: "2026-12-13").isEmpty)
        XCTAssertTrue(p.sessions(on: "2026-12-29").isEmpty)
    }

    func testEnduranceGrowsByStepAndLighterWeekShrinks() {
        let growth = StudioGrowth(enduranceStep: 0.1, lighterEvery: 4, lighterShare: 0.6)
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 5, template: [run(45)], growth: growth)])
        // Weeks 0,1,2 grow, week 3 is lighter, week 4 continues from three weeks of growth.
        XCTAssertEqual(p.week(0).first?.minutes, 45)
        XCTAssertEqual(p.week(1).first?.minutes, 50)
        XCTAssertEqual(p.week(3).first?.minutes, 27)
        XCTAssertTrue(p.isLighterWeek(3))
        XCTAssertEqual(p.week(4).first?.minutes, 60)
        // Warm-up and cool-down keep their length; only the main step grows.
        guard case .endurance(let e) = p.week(1).first!.content else { return XCTFail() }
        XCTAssertEqual(e.steps[0].length, .seconds(600))
        XCTAssertEqual(e.steps[1].length, .seconds(1980))
    }

    func testStrengthAddsSetsAndLighterWeekKeepsWarmups() {
        let growth = StudioGrowth(addSetEveryWeeks: 2, lighterEvery: 4, lighterShare: 0.5)
        let p = plan(phases: [StudioPhase(kind: .accumulation, weeks: 4, template: [lift()], growth: growth)])
        func sets(_ w: Int) -> [StudioSet] {
            guard case .strength(let s) = p.week(w).first!.content else { return [] }
            return s.exercises[0].sets
        }
        XCTAssertEqual(sets(0).count, 4)
        XCTAssertEqual(sets(2).count, 5)
        XCTAssertEqual(sets(3).filter { $0.kind == .warmup }.count, 1)
        XCTAssertEqual(sets(3).filter { $0.kind != .warmup }.count, 2)
    }

    func testPlanRoundTripsThroughJSON() {
        let p = plan(phases: [StudioPhase(kind: .base, weeks: 2, template: [run(40), lift()])], overrides: [1: [run(30)]])
        let raw = p.encoded()
        XCTAssertNotNil(raw)
        XCTAssertEqual(StudioPlan.decode(raw), p)
    }

    // MARK: Sessions

    func testIntentAndTargetsMapToEffort() {
        XCTAssertEqual(run(40, effort: .threshold).intent, .hard)
        XCTAssertEqual(run(40, effort: .steady).intent, .moderate)
        XCTAssertEqual(run(40).intent, .easy)
        XCTAssertEqual(StudioTarget.zone(2).effort, .easy)
        XCTAssertEqual(StudioTarget.criticalSpeedShare(low: 1.02, high: 1.08).effort, .hard)
        XCTAssertTrue(StudioEffort.threshold.isHard)
        XCTAssertFalse(StudioEffort.tempo.isHard)
    }

    func testRepeatGroupsFlattenInOrder() {
        let group = StudioStep(role: .work, length: .seconds(0), children: [
            StudioStep(id: "on", role: .work, length: .seconds(180), target: .effort(.hard)),
            StudioStep(id: "off", role: .recover, length: .untilHeartRateBelow(bpm: 120, maxSeconds: 180)),
        ], repeats: 3)
        XCTAssertEqual(group.flattened.map(\.id), ["on", "off", "on", "off", "on", "off"])
    }

    func testShrinkageTowardsPrior() {
        let none = StudioEstimate.shrunk(personal: 4.0, observations: 0, prior: 3.0, priorStrength: 5, spread: 1)
        XCTAssertEqual(none.value, 3.0, accuracy: 1e-9)
        XCTAssertEqual(none.basis, .population)
        let many = StudioEstimate.shrunk(personal: 4.0, observations: 45, prior: 3.0, priorStrength: 5, spread: 1)
        XCTAssertEqual(many.value, 3.9, accuracy: 1e-9)
        XCTAssertEqual(many.basis, .personal)
    }

    // MARK: Changing one week

    func testMovingReplacingAndRemovingTouchOnlyThatWeek() {
        let base = StudioPhase(id: "p1", kind: .base, weeks: 3, template: [run(40), lift()])
        let p = plan(phases: [base])
        let moved = p.moving(sessionId: "run-\(TrainingWeekday.tuesday.rawValue)-40", inWeek: 1, to: .thursday, now: 5)
        XCTAssertEqual(moved.week(1).first { $0.family == .running }?.weekday, .thursday)
        XCTAssertTrue(moved.week(1).first { $0.family == .running }?.reasons.contains(.wantedByWearer) ?? false)
        XCTAssertEqual(moved.week(0), p.week(0))
        XCTAssertEqual(moved.week(2), p.week(2))
        XCTAssertEqual(moved.phases, p.phases, "the template stays")
        XCTAssertEqual(moved.updatedAt, 5)

        var longer = p.week(2)[0]
        longer.minutes = 55
        let replaced = p.replacing(longer, inWeek: 2, now: 6)
        XCTAssertEqual(replaced.week(2)[0].minutes, 55)
        XCTAssertEqual(replaced.week(1), p.week(1))

        let removed = p.removing(sessionId: "lift-\(TrainingWeekday.monday.rawValue)", inWeek: 0, now: 7)
        XCTAssertFalse(removed.week(0).contains { $0.family == .strength })
        XCTAssertTrue(removed.week(1).contains { $0.family == .strength })

        // Unknown ids and a move to the same day change nothing.
        XCTAssertEqual(p.moving(sessionId: "nope", inWeek: 0, to: .friday, now: 9), p)
        XCTAssertEqual(p.removing(sessionId: "nope", inWeek: 0, now: 9), p)
    }
}
