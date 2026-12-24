import XCTest
@testable import StrandTraining

/// "Your week" and the weekly question (round 2 B.4.2, B.2.3).
final class StudioWeekRecapTests: XCTestCase {

    /// Monday 2026-12-14.
    private let monday = "2026-12-14"

    private func run(_ id: String, _ day: TrainingWeekday, _ minutes: Int = 40, effort: StudioEffort = .easy,
                     key: Bool = false) -> StudioSession {
        StudioSession(id: id, family: .running, effort: effort, title: "Run", weekday: day, minutes: minutes, isKey: key,
                      content: .endurance(StudioEndurance(steps: [
                        StudioStep(id: "w", role: .warmup, length: .seconds(600), target: .effort(.recovery)),
                        StudioStep(id: "m", role: .steady, length: .seconds((minutes - 15) * 60), target: .effort(effort)),
                        StudioStep(id: "c", role: .cooldown, length: .seconds(300), target: .effort(.recovery)),
                      ])))
    }

    private func working(_ n: Int, top: Bool = false) -> [StudioSet] {
        (0..<n).map { i in StudioSet(kind: top && i == 0 ? .top : .working, repsMin: 5, rir: 2) }
    }

    /// Squat 4, bench with a top set 3, curl 3, raise 3: 13 working sets.
    private func lift(_ id: String, _ day: TrainingWeekday) -> StudioSession {
        StudioSession(id: id, family: .strength, effort: .hard, title: "Full body", weekday: day, minutes: 60,
                      content: .strength(StudioStrength(exercises: [
                        StudioExercise(id: "sq", exerciseId: "sq", sets: [StudioSet(kind: .warmup, repsMin: 8)] + working(4)),
                        StudioExercise(id: "bp", exerciseId: "bb", sets: working(3, top: true)),
                        StudioExercise(id: "cu", exerciseId: "curl", sets: working(3)),
                        StudioExercise(id: "ra", exerciseId: "raise", sets: working(3)),
                      ])))
    }

    private var template: [StudioSession] {
        [lift("l", .monday), run("e1", .wednesday), run("k", .friday, 60, effort: .hard, key: true),
         run("e2", .saturday, 50)]
    }

    private func plan(_ phases: [StudioPhase], minutes: Int = 90) -> StudioPlan {
        StudioPlan(title: "T", goals: StudioGoalStack([StudioGoal(id: "g", kind: .endurance)]),
                   availability: StudioAvailability(days: TrainingWeekday.allCases.map { .init(weekday: $0, minutes: minutes) }),
                   setup: StudioSetup(), startDay: monday, phases: phases, createdAt: 0)
    }

    private var base: StudioPlan { plan([StudioPhase(kind: .base, weeks: 4, template: template)]) }

    private func minutes(_ offer: StudioOffer, _ id: String) -> Int? {
        offer.changes.values.flatMap { $0 }.first { $0.id == id }?.minutes
    }

    private func sets(_ s: StudioSession?) -> [Int] {
        guard case .strength(let st)? = s?.content else { return [] }
        return st.exercises.map { $0.sets.filter { $0.kind != .warmup }.count }
    }

    // MARK: When it shows

    func testShowsFromSundayEveningThroughTheFirstThreeDays() {
        let p = base
        XCTAssertNil(StudioWeekRecap.showing(plan: p, today: "2026-12-20", minuteOfDay: 16 * 60 + 59))
        XCTAssertEqual(StudioWeekRecap.showing(plan: p, today: "2026-12-20", minuteOfDay: 17 * 60), 0)
        XCTAssertEqual(StudioWeekRecap.showing(plan: p, today: "2026-12-21", minuteOfDay: 8 * 60), 0)
        XCTAssertEqual(StudioWeekRecap.showing(plan: p, today: "2026-12-23", minuteOfDay: 23 * 60), 0)
        XCTAssertNil(StudioWeekRecap.showing(plan: p, today: "2026-12-24", minuteOfDay: 8 * 60))
        XCTAssertNil(StudioWeekRecap.showing(plan: p, today: "2026-12-16", minuteOfDay: 20 * 60))
        XCTAssertNil(StudioWeekRecap.showing(plan: p, today: "2026-12-13", minuteOfDay: 20 * 60))
    }

    // MARK: The range

    func testFourInFiveDaysMakeAGoodWeek() throws {
        let three = try XCTUnwrap(StudioWeekRecap.make(plan: base, weekIndex: 0, doneDays: 3, today: "2026-12-21"))
        XCTAssertEqual(three.planned, 4)
        XCTAssertEqual(three.lowerBound, 3)
        XCTAssertTrue(three.good)
        let two = try XCTUnwrap(StudioWeekRecap.make(plan: base, weekIndex: 0, doneDays: 2, today: "2026-12-21"))
        XCTAssertFalse(two.good)
        // More recorded days than planned read as all of them.
        XCTAssertEqual(StudioWeekRecap.make(plan: base, weekIndex: 0, doneDays: 6, today: "2026-12-21")?.done, 4)
    }

    func testKeyDaysRaiseTheLowEndAndOneIsTheLeast() throws {
        let allKey = plan([StudioPhase(kind: .base, weeks: 2, template: [
            run("a", .monday, key: true), run("b", .wednesday, key: true), run("c", .friday, key: true),
        ])])
        XCTAssertEqual(StudioWeekRecap.make(plan: allKey, weekIndex: 0, doneDays: 2, today: "2026-12-21")?.lowerBound, 3)
        let one = plan([StudioPhase(kind: .base, weeks: 2, template: [run("a", .monday)])])
        XCTAssertEqual(StudioWeekRecap.make(plan: one, weekIndex: 0, doneDays: 0, today: "2026-12-21")?.lowerBound, 1)
    }

    func testNamesNextWeeksFirstSessionAndPhase() throws {
        let p = plan([StudioPhase(kind: .base, weeks: 1, template: template),
                      StudioPhase(kind: .build, weeks: 2, template: template)])
        let recap = try XCTUnwrap(StudioWeekRecap.make(plan: p, weekIndex: 0, doneDays: 4, today: "2026-12-21"))
        XCTAssertEqual(recap.next?.day, "2026-12-21")
        XCTAssertEqual(recap.next?.session.id, "l")
        XCTAssertEqual(recap.nextPhase, .build)
        XCTAssertTrue(recap.asks)
        // The last week has nothing after it to ask about.
        let last = try XCTUnwrap(StudioWeekRecap.make(plan: p, weekIndex: 2, doneDays: 4, today: "2027-01-04"))
        XCTAssertNil(last.next)
        XCTAssertFalse(last.asks)
    }

    // MARK: The weekly question

    func testAboutRightChangesNothing() {
        XCTAssertNil(PlanFeedback.weekAnswerOffer(plan: base, week: 1, answer: .aboutRight, today: "2026-12-21"))
    }

    func testTooMuchNeverCutsAMainLiftNorAHardRun() throws {
        // A beginner's session: one set per accessory, so before the fix only the main lift had sets to spare.
        let beginner = StudioSession(id: "b", family: .strength, effort: .hard, title: "Full body", weekday: .monday,
                                     minutes: 45, content: .strength(StudioStrength(exercises: [
                                        StudioExercise(id: "sq", exerciseId: "sq", sets: working(3)),
                                        StudioExercise(id: "bp", exerciseId: "bb", sets: working(3)),
                                        StudioExercise(id: "cu", exerciseId: "curl", sets: working(1)),
                                        StudioExercise(id: "ra", exerciseId: "raise", sets: working(1)),
                                     ])))
        let tempo = run("t", .wednesday, 45, effort: .hard)
        let p = plan([StudioPhase(kind: .base, weeks: 4, template: [beginner, tempo, run("e", .saturday)])])
        let offer = try XCTUnwrap(PlanFeedback.weekAnswerOffer(plan: p, week: 1, answer: .tooMuch, today: "2026-12-21"))
        let after = offer.changes.values.flatMap { $0 }.first { $0.id == "b" }
        // The session's main lift (its first exercise) keeps every set; one-set accessories keep their one set.
        let left = after.map(sets) ?? [3, 3, 1, 1]
        XCTAssertEqual(left[0], 3)
        XCTAssertTrue(left.allSatisfy { $0 >= 1 }, "\(left)")
        // The hard run keeps its length; only the easy one is shortened.
        XCTAssertNil(minutes(offer, "t"))
        XCTAssertLessThan(try XCTUnwrap(minutes(offer, "e")), 40)
    }

    func testTooMuchShortensEasySessionsAndTrimsAccessories() throws {
        let p = base
        let offer = try XCTUnwrap(PlanFeedback.weekAnswerOffer(plan: p, week: 1, answer: .tooMuch, today: "2026-12-21"))
        XCTAssertEqual(offer.kind, .nextWeek)
        XCTAssertEqual(offer.id, "weekAnswer:\(p.id):1")
        XCTAssertEqual(offer.because, [PlanFeedback.Because.weekTooMuch.rawValue])
        // Easy runs about a tenth shorter, the key run untouched.
        XCTAssertLessThanOrEqual(try XCTUnwrap(minutes(offer, "e1")), 36)
        XCTAssertLessThanOrEqual(try XCTUnwrap(minutes(offer, "e2")), 45)
        XCTAssertNil(offer.changes["2026-12-25"])
        // 13 working sets to at most 11 (90 %), the accessories first, the squat and the top-set bench kept.
        let lift = offer.changes["2026-12-21"]?.first { $0.id == "l" }
        let after = sets(lift)
        XCTAssertLessThanOrEqual(after.reduce(0, +), 11)
        XCTAssertEqual(after[0], 4)
        XCTAssertEqual(after[1], 3)
        XCTAssertTrue(after.allSatisfy { $0 >= 1 })
    }

    func testTooLittleGrowsOnlyEasyEnduranceWithinTheCaps() throws {
        let offer = try XCTUnwrap(PlanFeedback.weekAnswerOffer(plan: base, week: 1, answer: .tooLittle,
                                                               today: "2026-12-21"))
        XCTAssertEqual(offer.because, [PlanFeedback.Because.weekTooLittle.rawValue])
        let e1 = try XCTUnwrap(minutes(offer, "e1")), e2 = try XCTUnwrap(minutes(offer, "e2"))
        XCTAssertGreaterThan(e1, 40)
        XCTAssertLessThanOrEqual(e1, 44)
        XCTAssertLessThanOrEqual(e2, 55)
        XCTAssertNil(offer.changes["2026-12-25"], "the key run never grows")
        // One more set on the last accessory.
        XCTAssertEqual(sets(offer.changes["2026-12-21"]?.first { $0.id == "l" }), [4, 3, 3, 4])
        // The weekly ceiling: the grown running minutes stay under 1.2 × the week before.
        let applied = PlanAdaptation.apply(offer, to: base)
        let running = { (w: [StudioSession]) in
            w.filter { $0.family == .running && PlanRepair.grows($0) }
                .map { StudioDuration.minutes($0, profile: nil) }.reduce(0, +)
        }
        XCTAssertLessThanOrEqual(running(applied.week(1)), running(base.week(0)) * StudioConstants.weeklyCeiling + 0.5)
    }

    func testTooLittleStopsAtTheDaysMinutes() throws {
        let tight = plan([StudioPhase(kind: .base, weeks: 3, template: template)], minutes: 42)
        let offer = PlanFeedback.weekAnswerOffer(plan: tight, week: 1, answer: .tooLittle, today: "2026-12-21")
        XCTAssertLessThanOrEqual(offer.flatMap { minutes($0, "e1") } ?? 40, 42)
    }

    func testOnlyDaysFromTodayChange() throws {
        let offer = try XCTUnwrap(PlanFeedback.weekAnswerOffer(plan: base, week: 1, answer: .tooMuch, today: "2026-12-24"))
        XCTAssertTrue(offer.changes.keys.allSatisfy { $0 >= "2026-12-24" })
        XCTAssertNil(offer.changes["2026-12-21"])
    }

    func testNotAskedBeforeATaperALighterWeekOrAComeback() {
        let taper = plan([StudioPhase(kind: .build, weeks: 1, template: template),
                          StudioPhase(kind: .taper, weeks: 1, template: template)])
        XCTAssertFalse(PlanFeedback.asksWeekQuestion(plan: taper, week: 1))
        XCTAssertNil(PlanFeedback.weekAnswerOffer(plan: taper, week: 1, answer: .tooMuch, today: "2026-12-21"))
        let rhythm = plan([StudioPhase(kind: .base, weeks: 4, template: template,
                                       growth: StudioGrowth(lighterEvery: 2))])
        XCTAssertFalse(PlanFeedback.asksWeekQuestion(plan: rhythm, week: 1))
        var comeback = base
        comeback.overrides[1] = template.map { PlanAdaptation.lighter($0) }
        XCTAssertFalse(PlanFeedback.asksWeekQuestion(plan: comeback, week: 1))
    }

    /// The lighter week itself needs no repair. The weeks after it may be eased by the growth caps, which then measure
    /// from the lighter week: after "too much" the plan does not jump straight back (agent decision, round 2).
    func testATooMuchWeekNeedsNoRepair() throws {
        let request = StudioRequest(goals: StudioGoalStack([StudioGoal(id: "e", kind: .endurance, family: .running),
                                                            StudioGoal(id: "s", kind: .strength)]),
                                    availability: StudioAvailability(days: [
                                        .init(weekday: .monday, minutes: 60), .init(weekday: .wednesday, minutes: 60),
                                        .init(weekday: .friday, minutes: 60), .init(weekday: .saturday, minutes: 75),
                                    ]),
                                    setup: StudioSetup(experience: .intermediate), periodization: .automatic,
                                    profile: AthleteProfile(experience: .intermediate, computedFor: PlanSolverTests.start),
                                    startDay: PlanSolverTests.start, today: PlanSolverTests.start, openEndedWeeks: 8)
        let solved = try XCTUnwrap(PlanSolver.solve(request, catalog: PlanSolverTests.library).first).plan
        let context = ValidationContext(catalogue: PlanSolverTests.library, today: solved.startDay)
        let week = try XCTUnwrap((1..<solved.totalWeeks).first { PlanFeedback.asksWeekQuestion(plan: solved, week: $0) })
        let offer = try XCTUnwrap(PlanFeedback.weekAnswerOffer(plan: solved, week: week, answer: .tooMuch,
                                                               today: solved.weekStart(week)))
        let findings = PlanValidator.validate(PlanAdaptation.apply(offer, to: solved), context: context).findings
        let before = Set(PlanValidator.validate(solved, context: context).findings
            .filter { $0.severity == .repaired }.map(\.code))
        let own = findings.filter { $0.severity == .repaired && $0.weekIndex == week && !before.contains($0.code) }
        XCTAssertTrue(own.isEmpty, "\(own)")
    }

    func testTheWeekAnswerHasOneIdPerWeek() {
        let a = StudioFeedback.week(planId: "p", week: 3, day: "2026-12-20", answer: .tooMuch, createdAt: 1)
        let b = StudioFeedback.week(planId: "p", week: 3, day: "2026-12-21", answer: .tooLittle, createdAt: 2)
        XCTAssertEqual(a.id, b.id)
        XCTAssertTrue(a.isValid)
        XCTAssertEqual(b.value, -1)
    }
}
