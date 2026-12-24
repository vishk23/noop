import XCTest
@testable import StrandTraining

/// What the wearer's answers change (round 2 B.2.2, B.2.4 to B.2.7).
final class StudioFeedbackTests: XCTestCase {

    /// Monday 2026-12-14.
    private let monday = "2026-12-14"

    private func run(_ id: String, _ day: TrainingWeekday, _ minutes: Int = 40, effort: StudioEffort = .easy,
                     key: Bool = false, serves: [String] = [], family: PlannedDay.Family = .running) -> StudioSession {
        StudioSession(id: id, family: family, effort: effort, title: "Run", weekday: day, minutes: minutes, isKey: key,
                      serves: serves,
                      content: .endurance(StudioEndurance(steps: [
                        StudioStep(id: "w", role: .warmup, length: .seconds(600), target: .effort(.recovery)),
                        StudioStep(id: "m", role: .steady, length: .seconds((minutes - 15) * 60),
                                   target: .pace(fastS: 330, slowS: 360)),
                        StudioStep(id: "c", role: .cooldown, length: .seconds(300), target: .effort(.recovery)),
                      ])))
    }

    private func lift(_ id: String, _ day: TrainingWeekday) -> StudioSession {
        StudioSession(id: id, family: .strength, effort: .hard, title: "Full body", weekday: day, minutes: 50,
                      content: .strength(StudioStrength(exercises: [
                        StudioExercise(id: "sq", exerciseId: "sq", sets: [StudioSet(kind: .working, repsMin: 5, rir: 2)]),
                        StudioExercise(id: "bp", exerciseId: "bb", sets: [StudioSet(kind: .working, repsMin: 5, rir: 2)]),
                      ])))
    }

    private let library = [
        TrainingExercise(id: "sq", title: "Back Squat", mode: .weightReps, primaryMuscleId: "quadriceps",
                         secondaryMuscleIds: ["glutes"], equipmentIds: ["barbell"]),
        TrainingExercise(id: "bb", title: "Barbell Bench Press", mode: .weightReps, primaryMuscleId: "chest",
                         secondaryMuscleIds: ["triceps", "front_delts"], equipmentIds: ["barbell"]),
    ]

    private func plan(_ template: [StudioSession], goals: [StudioGoal] = [StudioGoal(id: "h", kind: .health)],
                      phases: Int = 1) -> StudioPlan {
        StudioPlan(title: "T", goals: StudioGoalStack(goals),
                   availability: StudioAvailability(days: TrainingWeekday.allCases.map { .init(weekday: $0, minutes: 90) }),
                   setup: StudioSetup(), startDay: monday,
                   phases: (0..<phases).map { _ in StudioPhase(kind: .base, weeks: 4, template: template) }, createdAt: 0)
    }

    private func feeling(_ family: PlannedDay.Family, _ value: Int, _ day: String, _ n: Int) -> StudioFeedback {
        StudioFeedback(id: "f\(n)", planId: "p", day: day, kind: .feeling, sessionId: "s\(n)", family: family,
                       value: value, createdAt: n)
    }

    // MARK: Summary

    func testTheSummaryFindsLikedAndRoughKinds() {
        let rows = [feeling(.running, -1, "2026-12-01", 1), feeling(.running, -2, "2026-12-05", 2),
                    feeling(.running, -1, "2026-12-10", 3), feeling(.cycling, 2, "2026-12-03", 4),
                    feeling(.cycling, 1, "2026-12-09", 5), feeling(.walking, 2, "2026-12-09", 6)]
        let s = StudioFeedbackSummary.make(rows, today: monday)
        XCTAssertEqual(s.unpleasant, .running)
        XCTAssertEqual(s.preferred, [.cycling], "one answer is not a liking")
        XCTAssertEqual(s.feelingByFamily[.running]?.n, 3)
        // A good answer in between breaks the run of rough ones.
        let mixed = StudioFeedbackSummary.make(rows + [feeling(.running, 1, "2026-12-11", 7)], today: monday)
        XCTAssertNil(mixed.unpleasant)
        // Answers older than the window do not count.
        XCTAssertNil(StudioFeedbackSummary.make(rows, today: "2027-01-20").unpleasant)
    }

    func testTheLatestExerciseAnswerWinsAndLengthNeedsTwo() {
        let s0 = run("e", .tuesday)
        var rows = [StudioFeedback.exercise("sq", planId: "p", day: "2026-12-01", likes: false, createdAt: 1),
                    StudioFeedback.exercise("bb", planId: "p", day: "2026-12-02", likes: true, createdAt: 2),
                    StudioFeedback.length(planId: "p", day: "2026-12-08", session: s0, tooLong: true, createdAt: 3)]
        XCTAssertEqual(StudioFeedbackSummary.make(rows, today: monday).disliked, ["sq"])
        XCTAssertEqual(StudioFeedbackSummary.make(rows, today: monday).liked, ["bb"])
        XCTAssertNil(StudioFeedbackSummary.make(rows, today: monday).lengthTrend(sessionId: "e"))
        rows.append(.length(planId: "p", day: "2026-12-01", session: s0, tooLong: true, createdAt: 4))
        XCTAssertEqual(StudioFeedbackSummary.make(rows, today: monday).lengthTrend(sessionId: "e"), 1)
        rows.append(StudioFeedback.exercise("sq", planId: "p", day: "2026-12-12", likes: true, createdAt: 9))
        XCTAssertTrue(StudioFeedbackSummary.make(rows, today: monday).liked.contains("sq"))
        XCTAssertEqual(StudioFeedback.exercise("sq", planId: "q", day: monday, likes: true, createdAt: 0).id, "exercise:sq")
    }

    // MARK: Another kind

    private var rough: StudioFeedbackSummary {
        StudioFeedbackSummary.make([feeling(.running, -1, "2026-12-01", 1), feeling(.running, -2, "2026-12-05", 2),
                                    feeling(.running, -1, "2026-12-10", 3), feeling(.cycling, 2, "2026-12-03", 4),
                                    feeling(.cycling, 1, "2026-12-09", 5)], today: monday)
    }

    func testRoughRunningBecomesALikedRideButNeverTheKeyOrLongRun() throws {
        var long = run("long", .sunday, 80, key: true)
        long.reasons = [.keyLongSession]
        let p = plan([run("e1", .tuesday), run("k", .thursday, 50, effort: .hard, key: true), long])
        let offer = try XCTUnwrap(PlanFeedback.otherKindOffer(plan: p, today: monday, summary: rough))
        XCTAssertEqual(offer.kind, .otherKind)
        XCTAssertEqual(offer.values["to"], "cycling")
        let changed = offer.changes.values.flatMap { $0 }
        XCTAssertEqual(changed.first { $0.id == "e1" }?.family, .cycling)
        XCTAssertEqual(changed.first { $0.id == "e1" }?.minutes, 40)
        XCTAssertFalse(changed.contains { ($0.id == "k" || $0.id == "long") && $0.family != .running })
        XCTAssertNil(PlanFeedback.otherKindOffer(plan: p, today: monday, summary: .make([], today: monday)))
    }

    func testARaceSportIsTakenByFeelNotSwapped() throws {
        let p = plan([run("e1", .tuesday, serves: ["race"])],
                     goals: [StudioGoal(id: "race", kind: .endurance, family: .running)])
        let offer = try XCTUnwrap(PlanFeedback.otherKindOffer(plan: p, today: monday, summary: rough))
        let s = try XCTUnwrap(offer.changes.values.flatMap { $0 }.first { $0.id == "e1" })
        XCTAssertEqual(s.family, .running)
        guard case .endurance(let e) = s.content else { return XCTFail() }
        XCTAssertFalse(e.flattened.contains { if case .pace? = $0.target { return true }; return false })
        XCTAssertTrue(offer.because.contains(PlanFeedback.Because.byFeel.rawValue))
    }

    func testPreferredKindsServeOnlyGoalsWithoutASport() {
        var setup = StudioSetup(experience: .intermediate)
        setup.preferredFamilies = [.cycling]
        let health = StudioGoalStack([StudioGoal(id: "h", kind: .health)])
        XCTAssertEqual(SolverDemands.freeFamily(stack: health, preferred: setup.preferredFamilies), .cycling)
        let runner = StudioGoalStack([StudioGoal(id: "r", kind: .endurance, family: .running),
                                      StudioGoal(id: "h", kind: .health)])
        XCTAssertEqual(SolverDemands.family(of: runner.goals[1], stack: runner, preferred: [.cycling]), .running)
        XCTAssertEqual(SolverDemands.freeFamily(stack: health, preferred: nil), .walking)
        // An older setup without the field still decodes.
        let json = try! JSONEncoder().encode(StudioSetup())
        var object = try! JSONSerialization.jsonObject(with: json) as! [String: Any]
        object.removeValue(forKey: "preferredFamilies")
        XCTAssertNoThrow(try JSONDecoder().decode(StudioSetup.self, from: JSONSerialization.data(withJSONObject: object)))
    }

    // MARK: A sore spot

    func testAKneeSparesSquatsAndRuns() throws {
        let p = plan([lift("l", .monday), run("e1", .wednesday)])
        let offer = try XCTUnwrap(PlanFeedback.spareOffer(plan: p, today: monday, parts: [.knee], library: library))
        let changed = offer.changes.values.flatMap { $0 }
        guard case .strength(let st)? = changed.first(where: { $0.id == "l" })?.content else { return XCTFail() }
        XCTAssertFalse(st.exercises.contains { $0.exerciseId == "sq" })
        XCTAssertEqual(changed.first { $0.id == "e1" }?.family, .cycling)
        XCTAssertEqual(offer.values["until"], StudioDay.add(monday, 13))
        // Two weeks, not more.
        XCTAssertFalse(offer.changes.keys.contains { $0 > StudioDay.add(monday, 13) })
    }

    func testAShoulderKeepsTheRunsAndNothingLoadedGivesNothing() throws {
        let p = plan([lift("l", .monday), run("e1", .wednesday)])
        let offer = try XCTUnwrap(PlanFeedback.spareOffer(plan: p, today: monday, parts: [.shoulder], library: library))
        XCTAssertFalse(offer.changes.values.flatMap { $0 }.contains { $0.id == "e1" && $0.family != .running })
        XCTAssertNil(PlanFeedback.spareOffer(plan: plan([run("e1", .wednesday)]), today: monday, parts: [.wrist],
                                             library: library))
    }

    // MARK: Length

    func testOneLengthAnswerOnlyStoresAndTwoShortenTheBlock() throws {
        let p = plan([run("e1", .wednesday, 60)])
        let s = p.week(0)[0]
        let one = StudioFeedbackSummary.make([.length(planId: p.id, day: "2026-12-09", session: s, tooLong: true,
                                                      createdAt: 1)], today: monday)
        XCTAssertNil(PlanFeedback.lengthOffer(plan: p, sessionId: "e1", summary: one, today: monday))
        let two = StudioFeedbackSummary.make([
            .length(planId: p.id, day: "2026-12-09", session: s, tooLong: true, createdAt: 1),
            .length(planId: p.id, day: "2026-12-02", session: s, tooLong: true, createdAt: 2)], today: monday)
        let offer = try XCTUnwrap(PlanFeedback.lengthOffer(plan: p, sessionId: "e1", summary: two, today: monday))
        let minutes = offer.changes.values.flatMap { $0 }.filter { $0.id == "e1" }.map(\.minutes)
        XCTAssertEqual(minutes.count, 4, "every remaining week of the block")
        XCTAssertTrue(minutes.allSatisfy { $0 < 60 })
    }

    func testTooShortStopsAtTheDaysMinutes() throws {
        var p = plan([run("e1", .wednesday, 60)])
        p.availability = StudioAvailability(days: TrainingWeekday.allCases.map { .init(weekday: $0, minutes: 62) })
        let s = p.week(0)[0]
        let two = StudioFeedbackSummary.make([
            .length(planId: p.id, day: "2026-12-09", session: s, tooLong: false, createdAt: 1),
            .length(planId: p.id, day: "2026-12-02", session: s, tooLong: false, createdAt: 2)], today: monday)
        if let offer = PlanFeedback.lengthOffer(plan: p, sessionId: "e1", summary: two, today: monday) {
            XCTAssertTrue(offer.changes.values.flatMap { $0 }.allSatisfy { $0.minutes <= 62 })
        }
    }

    // MARK: Choose today's session

    func testTodayChoicesKeepTheSpacingAndStopAtTwo() {
        // Monday easy, Tuesday intervals, Wednesday easy, Thursday tempo, Saturday long.
        let p = plan([run("mo", .monday), run("tu", .tuesday, 50, effort: .hard, key: true), run("we", .wednesday),
                      run("th", .thursday, 45, effort: .threshold, key: true), run("sa", .saturday, 70, key: true)])
        let offers = PlanFeedback.todayChoices(plan: p, today: monday, advice: .push)
        XCTAssertFalse(offers.isEmpty)
        XCTAssertLessThanOrEqual(offers.count, PlanFeedback.todayChoiceCount)
        for o in offers {
            XCTAssertEqual(o.kind, .swap)
            // Two hard runs never land on neighbouring days.
            let days = o.changes.flatMap { d, ss in ss.filter { $0.effort.isHard }.map { _ in d } }
            let week = p.datedWeek(0).filter { d in !o.changes.keys.contains(d.day) && d.session.effort.isHard }.map(\.day)
            let all = (days + week).sorted()
            for (a, b) in zip(all, all.dropFirst()) { XCTAssertGreaterThanOrEqual(StudioDay.days(from: a, to: b) ?? 0, 2) }
        }
    }

    func testASportDayIsNeverChosen() {
        let sport = StudioSession(id: "club", family: .other, effort: .hard, title: "Club", weekday: .wednesday,
                                  minutes: 90, isKey: true, content: .fixed)
        let p = plan([run("mo", .monday), sport, run("fr", .friday, 30)])
        let offers = PlanFeedback.todayChoices(plan: p, today: monday)
        XCTAssertFalse(offers.isEmpty)
        XCTAssertFalse(offers.contains { $0.values["session"] == "club" })
        XCTAssertTrue(offers.allSatisfy { $0.changes.values.flatMap { $0 }.filter { $0.id == "club" }.isEmpty })
    }

    func testLikingKeepsAnExerciseInThePicks() {
        var p = plan([lift("l", .monday)])
        p.setup.avoided = ["sq"]
        let liked = p.liking("sq")
        XCTAssertTrue(liked.setup.wanted.contains("sq"))
        XCTAssertFalse(liked.setup.avoided.contains("sq"))
    }
}
