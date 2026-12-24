import XCTest
@testable import StrandTraining

final class PlanValidatorTests: XCTestCase {

    private let today = "2026-12-10"
    private let catalogue = TrainingStarterCatalog.exercises

    // MARK: Builders

    private func run(_ id: String, _ minutes: Int, effort: StudioEffort = .easy, on day: TrainingWeekday,
                     key: Bool = false, start: Int? = nil) -> StudioSession {
        StudioSession(id: id, family: .running, effort: effort, title: "Run", weekday: day, startMinute: start,
                      minutes: minutes, isKey: key, content: .endurance(StudioEndurance(steps: [
                        StudioStep(id: "\(id)-w", role: .warmup, length: .seconds(600), target: .effort(.recovery)),
                        StudioStep(id: "\(id)-m", role: .steady, length: .seconds((minutes - 15) * 60), target: .effort(effort)),
                        StudioStep(id: "\(id)-c", role: .cooldown, length: .seconds(300), target: .effort(.recovery)),
                      ])))
    }

    private func sets(_ n: Int, reps: Int = 8, rir: Double = 2) -> [StudioSet] {
        (0..<n).map { _ in StudioSet(repsMin: reps, repsMax: reps, rir: rir) }
    }

    private func lift(_ id: String, on day: TrainingWeekday, _ exercises: [(String, Int)], reps: Int = 8,
                      minutes: Int = 60, start: Int? = nil) -> StudioSession {
        StudioSession(id: id, family: .strength, effort: .hard, title: "Lift", weekday: day, startMinute: start,
                      minutes: minutes, content: .strength(StudioStrength(exercises: exercises.enumerated().map { k, e in
                        StudioExercise(id: "\(id)-\(k)", exerciseId: e.0, sets: sets(e.1, reps: reps))
                      })))
    }

    private func day(_ w: TrainingWeekday, _ minutes: Int = 90, double: Bool = false) -> StudioAvailability.Day {
        .init(weekday: w, minutes: minutes, allowsDouble: double)
    }

    private func plan(weeks: Int = 1, _ template: [StudioSession], days: [StudioAvailability.Day],
                      overrides: [Int: [StudioSession]] = [:], growth: StudioGrowth = .init(),
                      setup: StudioSetup = StudioSetup()) -> StudioPlan {
        StudioPlan(id: "p", title: "T", goals: StudioGoalStack([StudioGoal(id: "g", kind: .health)]),
                   availability: StudioAvailability(days: days), setup: setup, startDay: "2026-12-14",
                   phases: [StudioPhase(id: "ph", kind: .base, weeks: weeks, template: template, growth: growth)],
                   overrides: overrides, createdAt: 0)
    }

    private func context(limits: PlanLimits = .init(), spared: Set<BodyCare.Part> = [], equipment: Set<String> = [],
                         profile: AthleteProfile? = nil,
                         catalogue extra: [TrainingExercise] = []) -> ValidationContext {
        ValidationContext(catalogue: catalogue + extra, limits: limits, spared: spared, equipment: equipment,
                          profile: profile, today: today)
    }

    private func codes(_ findings: [StudioFinding], _ severity: StudioFinding.Severity = .repaired) -> [StudioFinding.Code] {
        findings.filter { $0.severity == severity }.map(\.code)
    }

    private func exercises(_ s: StudioSession?) -> [StudioExercise] {
        if case .strength(let st)? = s?.content { return st.exercises } else { return [] }
    }

    private func minutes(_ s: StudioSession) -> Double { StudioDuration.minutes(s, profile: nil) }

    // MARK: Safety

    func testStopBlocksThePlanWithoutRepair() {
        let p = plan([lift("l", on: .monday, [("barbell bench", 3)])], days: [day(.monday)])
        let (out, findings) = PlanValidator.validate(p, context: context(limits: PlanLimits(stop: true)))
        XCTAssertEqual(out, p)
        XCTAssertEqual(findings, [StudioFinding(code: .unsafeForLimits, severity: .blocking, values: ["limit": "stop"])])
    }

    func testNoMaxStrengthRaisesRepsToSix() {
        let p = plan([lift("l", on: .monday, [("noop:back-squat", 3)], reps: 3)], days: [day(.monday)])
        let (out, findings) = PlanValidator.validate(p, context: context(limits: PlanLimits(noMaxStrength: true)))
        let set = exercises(out.week(0).first).first?.sets.first
        XCTAssertEqual(set?.repsMin, 6)
        XCTAssertEqual(set?.repsMax, 8)
        XCTAssertEqual(codes(findings), [.maxStrengthHeldBack])
        XCTAssertEqual(findings.first?.values["sets"], "3")
    }

    // MARK: Exercises

    func testInventedExerciseIdsAreResolvedOrReplacedInTemplatesAndOverrides() {
        let invented = [("barbell bench", 3), ("noop:does-not-exist", 3), ("noop:romanian-hinge-thing", 3)]
        let p = plan(weeks: 3, [lift("l", on: .monday, invented)], days: [day(.monday)],
                     overrides: [1: [lift("o", on: .tuesday, invented)]])
        let (out, findings) = PlanValidator.validate(p, context: context())
        for i in 0..<out.totalWeeks {
            let ids = out.week(i).flatMap { exercises($0).map(\.exerciseId) }
            XCTAssertEqual(ids, ["noop:barbell-bench-press", "noop:romanian-deadlift"], "week \(i)")
        }
        let merged = findings.filter { $0.code == .exerciseMerged }
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.first?.values["to"], "noop:barbell-bench-press")
        let unknown = findings.filter { $0.code == .unknownExercise }
        XCTAssertEqual(Set(unknown.compactMap { $0.values["action"] }), ["removed", "replaced"])
        XCTAssertEqual(unknown.first { $0.values["action"] == "replaced" }?.values["to"], "noop:romanian-deadlift")
        XCTAssertEqual(findings.first { $0.sessionId == "o" }?.weekIndex, 1)
    }

    func testOneExerciseUnderTwoCatalogueIdsIsMerged() {
        let exdb = TrainingExercise(id: "exdb:0025", title: "Barbell Bench Press", mode: .weightReps,
                                    primaryMuscleId: "chest", equipmentIds: ["barbell", "bench"], source: .exerciseDB)
        let p = plan([lift("l", on: .monday, [("noop:barbell-bench-press", 3), ("exdb:0025", 2)])], days: [day(.monday)])
        let (out, findings) = PlanValidator.validate(p, context: context(catalogue: [exdb]))
        let list = exercises(out.week(0).first)
        XCTAssertEqual(list.map(\.exerciseId), ["noop:barbell-bench-press"])
        XCTAssertEqual(list.first?.sets.count, 5)
        XCTAssertEqual(findings.first { $0.code == .exerciseMerged }?.values["how"], "duplicate")
    }

    func testSparedKneeRemovesSquats() {
        let p = plan([lift("l", on: .monday, [("noop:back-squat", 3), ("noop:barbell-bench-press", 3)])],
                     days: [day(.monday)])
        let (out, findings) = PlanValidator.validate(p, context: context(spared: [.knee]))
        XCTAssertEqual(exercises(out.week(0).first).map(\.exerciseId), ["noop:barbell-bench-press"])
        let f = findings.first { $0.code == .sparedPartLoaded }
        XCTAssertEqual(f?.values["exercise"], "noop:back-squat")
        XCTAssertEqual(f?.values["action"], "removed")
        XCTAssertEqual(f?.values["parts"], "knee")
    }

    func testMissingEquipmentSwapsToWhatIsAtHand() {
        let p = plan([lift("l", on: .monday, [("noop:barbell-bench-press", 3)])], days: [day(.monday)])
        let gear: Set<String> = ["dumbbell", "bench"]
        let (out, findings) = PlanValidator.validate(p, context: context(equipment: gear))
        let id = exercises(out.week(0).first).first?.exerciseId
        XCTAssertNotEqual(id, "noop:barbell-bench-press")
        let swapped = catalogue.first { $0.id == id }
        XCTAssertNotNil(swapped)
        XCTAssertTrue(TrainingEquipmentCatalog.matches(swapped?.equipmentIds ?? [], available: gear))
        XCTAssertEqual(findings.first { $0.code == .missingEquipment }?.values["action"], "replaced")
    }

    // MARK: Endurance

    func testWeeklyEnduranceJumpIsCapped() {
        let p = plan([run("a", 50, on: .monday), run("b", 50, on: .wednesday), run("c", 50, on: .friday)],
                     days: [day(.monday), day(.wednesday), day(.friday)])
        let profile = AthleteProfile(recentRunMinutesPerWeek: 100, computedFor: today)
        let (out, findings) = PlanValidator.validate(p, context: context(profile: profile))
        let total = out.week(0).map(minutes).reduce(0, +)
        XCTAssertLessThanOrEqual(total, 120.5)
        XCTAssertGreaterThan(total, 117)
        let f = findings.first { $0.code == .enduranceJumpCapped }
        XCTAssertEqual(f?.values["kind"], "week")
        XCTAssertEqual(f?.values["limit"], "120")
    }

    func testSingleSessionAndGrowthStepAreCapped() {
        let p = plan(weeks: 3, [run("long", 90, on: .sunday, key: true)], days: [day(.sunday, 120)],
                     growth: StudioGrowth(enduranceStep: 0.25))
        let profile = AthleteProfile(longestRecentMinutes: [.running: 60], computedFor: today)
        let (out, findings) = PlanValidator.validate(p, context: context(profile: profile))
        XCTAssertEqual(out.phases[0].growth.enduranceStep, 0.10, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(minutes(out.week(0)[0]), 66.5)
        for i in 1..<3 {
            XCTAssertLessThanOrEqual(minutes(out.week(i)[0]), minutes(out.week(i - 1)[0]) * 1.1 + 0.5)
        }
        let kinds = Set(findings.filter { $0.code == .enduranceJumpCapped }.compactMap { $0.values["kind"] })
        XCTAssertEqual(kinds, ["growthStep", "session"])
    }

    // MARK: Days and spacing

    func testSessionTooLongForItsDayIsShortened() {
        let strength = lift("l", on: .thursday, [("noop:back-squat", 3), ("noop:barbell-bench-press", 3),
                                                  ("noop:barbell-row", 3), ("noop:barbell-curl", 3),
                                                  ("noop:triceps-pushdown", 3)], minutes: 20)
        let p = plan([run("r", 60, on: .tuesday), strength], days: [day(.tuesday, 45), day(.thursday, 20)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        let week = out.week(0)
        XCTAssertLessThanOrEqual(minutes(week.first { $0.id == "r" }!), 45.5)
        let lifted = week.first { $0.id == "l" }!
        XCTAssertLessThanOrEqual(minutes(lifted), 20.5)
        XCTAssertEqual(exercises(lifted).first?.exerciseId, "noop:back-squat")
        XCTAssertFalse(exercises(lifted).contains { $0.exerciseId == "noop:triceps-pushdown" })
        XCTAssertEqual(Set(findings.filter { $0.code == .sessionTooLongForDay }.compactMap(\.sessionId)), ["r", "l"])
    }

    func testHardSessionsTooCloseMoveToTheNextFeasibleDay() {
        let p = plan(weeks: 2, [run("int", 50, effort: .hard, on: .tuesday, key: true),
                                run("thr", 50, effort: .threshold, on: .wednesday)],
                     days: [day(.tuesday), day(.wednesday), day(.friday), day(.saturday)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        XCTAssertEqual(out.week(0).first { $0.id == "thr" }?.weekday, .friday)
        let f = findings.first { $0.code == .hardDaysTooClose }
        XCTAssertEqual(f?.values["action"], "moved")
        XCTAssertEqual(f?.values["hours"], "24")
    }

    func testHardSessionsTooCloseBecomeEasyWithoutAFreeDay() {
        let p = plan(weeks: 2, [run("int", 50, effort: .hard, on: .tuesday, key: true),
                                run("thr", 50, effort: .threshold, on: .wednesday)],
                     days: [day(.tuesday), day(.wednesday)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        let thr = out.week(1).first { $0.id == "thr" }
        XCTAssertEqual(thr?.weekday, .wednesday)
        XCTAssertEqual(thr?.effort, .easy)
        XCTAssertEqual(findings.first { $0.code == .hardDaysTooClose }?.values["action"], "easier")
    }

    func testHeavyLegsMoveAwayFromTheKeyRun() {
        let p = plan(weeks: 2, [lift("legs", on: .monday, [("noop:back-squat", 4), ("noop:leg-press", 3)]),
                                run("long", 60, on: .tuesday, key: true)],
                     days: [day(.monday), day(.tuesday), day(.thursday), day(.saturday)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        XCTAssertEqual(out.week(0).first { $0.id == "legs" }?.weekday, .thursday)
        XCTAssertEqual(findings.first { $0.code == .legsBeforeKeySession }?.values["hours"], "24")
    }

    func testHeavyLegsMoveAwayFromAHardClubTraining() {
        let club = StudioSession(id: "club", family: .other, effort: .hard, title: "Club training", weekday: .thursday,
                                 minutes: 90, content: .fixed)
        let p = plan(weeks: 2, [lift("legs", on: .wednesday, [("noop:back-squat", 4), ("noop:leg-press", 3)]), club],
                     days: [day(.monday), day(.wednesday), day(.thursday), day(.saturday)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        XCTAssertNotEqual(out.week(0).first { $0.id == "legs" }?.weekday, .wednesday)
        XCTAssertEqual(out.week(0).first { $0.id == "club" }?.weekday, .thursday, "a fixed session never moves")
        XCTAssertTrue(codes(findings).contains(.legsBeforeKeySession))
        let audit = PlanAudit.audit(p, context: context())
        XCTAssertTrue(audit.findings.contains { $0.code == .legsBeforeKeySession }, "the audit names it too")
    }

    func testAHardRunNextToAMatchMovesAndTheMatchStays() {
        let match = StudioSession(id: "sport-f-6", family: .other, effort: .steady, title: "Match", weekday: .saturday,
                                  minutes: 90, serves: ["f"], content: .fixed)
        let p = plan(weeks: 1, [run("int", 50, effort: .hard, on: .friday), match],
                     days: [day(.monday), day(.tuesday), day(.friday), day(.saturday)])
        let (out, _) = PlanValidator.validate(p, context: context())
        XCTAssertEqual(out.week(0).first { $0.id == "sport-f-6" }?.weekday, .saturday)
        let run = out.week(0).first { $0.id == "int" }
        XCTAssertTrue(run?.weekday != .friday || run?.effort.isHard == false, "\(String(describing: run))")
    }

    func testTooManyHardSetsForARegionTrimsAccessoriesFirst() {
        let p = plan([lift("l", on: .monday, [("noop:barbell-bench-press", 4), ("noop:push-up", 4),
                                              ("noop:incline-dumbbell-press", 4)])],
                     days: [day(.monday)])
        let before = StudioCatalogue(catalogue).hardSets(p.week(0))[.chest] ?? 0
        XCTAssertEqual(before, 12)
        let (out, findings) = PlanValidator.validate(p, context: context())
        XCTAssertEqual(StudioCatalogue(catalogue).hardSets(out.week(0))[.chest] ?? 0, 10)
        let list = exercises(out.week(0).first)
        XCTAssertEqual(list.map { $0.sets.count }, [4, 4, 2])
        let f = findings.first { $0.code == .tooManyHardSetsForRegion }
        XCTAssertEqual(f?.values["region"], "chest")
        XCTAssertEqual(f?.values["limit"], "10")
    }

    func testRegionLimitReadsThePersonalTolerance() {
        let p = plan([lift("l", on: .monday, [("noop:barbell-bench-press", 4), ("noop:push-up", 4)])],
                     days: [day(.monday)])
        let profile = AthleteProfile(volumeTolerance: [.chest: StudioEstimate(value: 5, low: 4, high: 6, basis: .personal)],
                                     computedFor: today)
        let (out, _) = PlanValidator.validate(p, context: context(profile: profile))
        XCTAssertEqual(exercises(out.week(0).first).map { $0.sets.count }, [4, 2])
    }

    func testSecondSessionOnADayWithoutDoublesMoves() {
        let p = plan([run("r", 40, on: .tuesday, start: 7 * 60), lift("l", on: .tuesday, [("noop:barbell-bench-press", 3)],
                                                                      start: 18 * 60)],
                     days: [day(.tuesday), day(.thursday)])
        let (out, findings) = PlanValidator.validate(p, context: context())
        XCTAssertEqual(out.week(0).first { $0.id == "l" }?.weekday, .thursday)
        XCTAssertEqual(out.week(0).first { $0.id == "r" }?.weekday, .tuesday)
        XCTAssertEqual(findings.first { $0.code == .doubleDayNotAllowed }?.sessionId, "l")
    }

    func testDoublesStayOnADayThatAllowsThem() {
        let p = plan([run("r", 40, on: .tuesday, start: 7 * 60), lift("l", on: .tuesday, [("noop:barbell-bench-press", 3)],
                                                                      start: 18 * 60)],
                     days: [day(.tuesday, double: true), day(.thursday)])
        let (_, findings) = PlanValidator.validate(p, context: context())
        XCTAssertFalse(findings.contains { $0.code == .doubleDayNotAllowed })
    }

    // MARK: Idempotence and determinism

    func testValidatingAValidatedPlanRepairsNothing() {
        let p = plan(weeks: 4, [
            lift("legs", on: .monday, [("noop:back-squat", 4), ("barbell bench", 6), ("noop:does-not-exist", 2),
                                       ("noop:push-up", 6)], reps: 3),
            run("int", 70, effort: .hard, on: .tuesday, key: true),
            run("thr", 50, effort: .threshold, on: .wednesday),
            run("long", 100, on: .sunday, key: true),
        ], days: [day(.monday), day(.tuesday, 60), day(.wednesday), day(.friday), day(.sunday, 120)],
            overrides: [2: [run("race", 40, effort: .hard, on: .saturday, key: true)]],
            growth: StudioGrowth(enduranceStep: 0.2, addSetEveryWeeks: 1))
        let profile = AthleteProfile(recentRunMinutesPerWeek: 150, longestRecentMinutes: [.running: 80],
                                     computedFor: today)
        let ctx = context(limits: PlanLimits(noMaxStrength: true), profile: profile)
        let (once, first) = PlanValidator.validate(p, context: ctx)
        XCTAssertFalse(codes(first).isEmpty)
        let (twice, second) = PlanValidator.validate(once, context: ctx)
        XCTAssertEqual(codes(second), [])
        XCTAssertEqual(twice, once)
        let (again, findingsAgain) = PlanValidator.validate(p, context: ctx)
        XCTAssertEqual(again, once)
        XCTAssertEqual(findingsAgain, first)
    }
}
