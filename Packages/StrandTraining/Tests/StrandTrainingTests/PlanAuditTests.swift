import XCTest
@testable import StrandTraining

final class PlanAuditTests: XCTestCase {

    private let today = "2026-12-10"

    // MARK: Builders

    private func step(_ role: StudioStep.Role, _ seconds: Int, _ effort: StudioEffort) -> StudioStep {
        StudioStep(role: role, length: .seconds(seconds), target: .effort(effort))
    }

    private func easyRun(_ id: String, on day: TrainingWeekday, minutes: Int = 45, start: Int? = nil) -> StudioSession {
        StudioSession(id: id, family: .running, effort: .easy, title: "Easy", weekday: day, startMinute: start,
                      minutes: minutes, content: .endurance(StudioEndurance(steps: [
                        step(.warmup, 600, .recovery), step(.steady, (minutes - 15) * 60, .easy),
                        step(.cooldown, 300, .recovery),
                      ])))
    }

    /// 10 min warm-up, 4 × (4 min hard, 2 min recovery), 10 min cool-down: 44 minutes, 16 of them hard.
    private func intervals(_ id: String, on day: TrainingWeekday, start: Int? = nil) -> StudioSession {
        StudioSession(id: id, family: .running, effort: .hard, title: "Intervals", weekday: day, startMinute: start,
                      minutes: 44, isKey: true, content: .endurance(StudioEndurance(steps: [
                        step(.warmup, 600, .recovery),
                        StudioStep(role: .work, length: .open,
                                   children: [step(.work, 240, .hard), step(.recover, 120, .recovery)], repeats: 4),
                        step(.cooldown, 600, .recovery),
                      ])))
    }

    private func lift(_ id: String, on day: TrainingWeekday, _ exercises: [(String, [StudioSet])], start: Int? = nil,
                      minutes: Int = 60) -> StudioSession {
        StudioSession(id: id, family: .strength, effort: .hard, title: "Lift", weekday: day, startMinute: start,
                      minutes: minutes, content: .strength(StudioStrength(exercises: exercises.enumerated().map {
                        StudioExercise(id: "\(id)-\($0.offset)", exerciseId: $0.element.0, sets: $0.element.1)
                      })))
    }

    private func hard(_ n: Int, rir: Double = 2) -> [StudioSet] { (0..<n).map { _ in StudioSet(repsMin: 8, rir: rir) } }

    private func plan(weeks: Int = 1, kind: StudioPhase.Kind = .base, goals: [StudioGoal] = [],
                      _ template: [StudioSession], overrides: [Int: [StudioSession]] = [:],
                      days: [TrainingWeekday] = [.monday, .tuesday, .thursday]) -> StudioPlan {
        StudioPlan(id: "p", title: "T", goals: StudioGoalStack(goals),
                   availability: StudioAvailability(days: days.map { .init(weekday: $0, minutes: 90) }),
                   setup: StudioSetup(), startDay: "2026-12-14",
                   phases: [StudioPhase(id: "ph", kind: kind, weeks: weeks, template: template)],
                   overrides: overrides, createdAt: 0)
    }

    private func audit(_ p: StudioPlan, profile: AthleteProfile? = nil) -> StudioAudit {
        PlanAudit.audit(p, context: ValidationContext(catalogue: TrainingStarterCatalog.exercises, profile: profile,
                                                      today: today))
    }

    private func codes(_ a: StudioAudit) -> [StudioFinding.Code] { a.findings.map(\.code) }

    // MARK: Numbers

    func testHandComputedTwoWeekPlan() {
        let bench = [StudioSet(kind: .warmup, repsMin: 10)] + hard(3) + [StudioSet(repsMin: 8, rir: 5)]
        let endurance = StudioGoal(id: "e", kind: .endurance, family: .running)
        let muscle = StudioGoal(id: "m", kind: .muscle, regions: [.chest])
        let p = plan(weeks: 2, goals: [endurance, muscle], [
            lift("lift", on: .monday, [("noop:barbell-bench-press", bench)], start: 18 * 60),
            easyRun("easy", on: .tuesday),
            intervals("int", on: .thursday, start: 7 * 60),
        ], overrides: [1: [easyRun("easy", on: .tuesday)]])
        let a = audit(p)

        // Week 0: recovery 10 + 5 (easy run) + 10 + 4 × 2 + 10 (intervals); easy 30; hard 4 × 4.
        XCTAssertEqual(a.effortMinutes, [[.recovery: 43, .easy: 30, .hard: 16], [.recovery: 15, .easy: 30]])
        // Three hard bench sets (the warm-up and the set at 5 RIR do not count): chest 3 directly, triceps and front
        // delts 1.5 each indirectly, kept as halves.
        XCTAssertEqual(StudioCatalogue(TrainingStarterCatalog.exercises).hardSets(p.week(0)),
                       [.chest: 3, .arms: 1.5, .shoulders: 1.5])
        XCTAssertEqual(a.hardSets, [[.chest: 3, .arms: 1.5, .shoulders: 1.5], [:]])
        // Load proxy: lift 60 min × zone 5; easy run 15 × 1 + 30 × 2; intervals 28 × 1 + 16 × 5.
        XCTAssertEqual(a.weeklyLoad, [483, 75] as [Double])
        // Monday 18:00 to Thursday 07:00.
        XCTAssertEqual(a.hardSpacingHours, [[61], []])
        // Endurance: minutes against 150 and one key session (three training days); muscle: chest sets against 6.
        let e0 = (89.0 / 150 + 1) / 2, e1 = (45.0 / 150 + 0) / 2
        XCTAssertEqual(a.goalCoverage["e"] ?? -1, (e0 + e1) / 2, accuracy: 1e-9)
        XCTAssertEqual(a.goalCoverage["m"] ?? -1, (3.0 / 6 + 0) / 2, accuracy: 1e-9)
        XCTAssertTrue(a.findings.allSatisfy { $0.severity == .info || $0.severity == .notice })
    }

    func testDistanceStepsUseCriticalSpeedOrTheDefaultPace() {
        let session = StudioSession(id: "d", family: .running, effort: .easy, title: "D", weekday: .monday, minutes: 0,
                                    content: .endurance(StudioEndurance(steps: [
                                        StudioStep(role: .steady, length: .meters(5000), target: .effort(.easy)),
                                        StudioStep(role: .work, length: .meters(1000), target: .effort(.threshold)),
                                    ])))
        // Default 6:00/km: 36 minutes in all.
        XCTAssertEqual(StudioDuration.minutes(session, profile: nil), 36, accuracy: 1e-9)
        // Critical speed 4 m/s: easy at 80 % of it (3.2 m/s), threshold at it.
        let profile = AthleteProfile(criticalSpeed: StudioEstimate(value: 4, basis: .measured), computedFor: today)
        let seconds = StudioDuration.effortSeconds(session, profile: profile)
        XCTAssertEqual(seconds[.easy] ?? 0, 5000 / 3.2, accuracy: 1e-9)
        XCTAssertEqual(seconds[.threshold] ?? 0, 250, accuracy: 1e-9)
    }

    // MARK: Findings, each once

    func testEasyShareLowUsesTheVolumeFloor() {
        let mixed = StudioSession(id: "m", family: .running, effort: .tempo, title: "M", weekday: .tuesday, minutes: 60,
                                  content: .endurance(StudioEndurance(steps: [
                                    step(.steady, 2400, .easy), step(.work, 1200, .tempo),
                                  ])))
        // 40 of 60 minutes easy: below the 0.70 floor of a week under three hours.
        let f = audit(plan([mixed])).findings.first { $0.code == .easyShareLow }
        XCTAssertEqual(f?.values["share"], "67")
        XCTAssertEqual(f?.values["floor"], "70")
        // 50 of 60 easy clears the low-volume floor.
        let lighter = StudioSession(id: "m", family: .running, effort: .tempo, title: "M", weekday: .tuesday,
                                    minutes: 60, content: .endurance(StudioEndurance(steps: [
                                        step(.steady, 3000, .easy), step(.work, 600, .tempo),
                                    ])))
        XCTAssertFalse(codes(audit(plan([lighter]))).contains(.easyShareLow))
    }

    func testEasyShareHighInABuildWeek() {
        let goal = StudioGoal(id: "e", kind: .endurance, family: .running)
        XCTAssertTrue(codes(audit(plan(kind: .build, goals: [goal], [easyRun("r", on: .tuesday)]))).contains(.easyShareHigh))
        XCTAssertFalse(codes(audit(plan(kind: .base, goals: [goal], [easyRun("r", on: .tuesday)]))).contains(.easyShareHigh))
    }

    func testRegionUnderTargetAndGoalUncovered() {
        let muscle = StudioGoal(id: "m", kind: .muscle, regions: [.chest])
        let mobility = StudioGoal(id: "mob", kind: .mobility)
        let a = audit(plan(goals: [muscle, mobility], [lift("l", on: .monday, [("noop:barbell-bench-press", hard(3))])]))
        let under = a.findings.first { $0.code == .regionUnderTarget }
        XCTAssertEqual(under?.values["region"], "chest")
        XCTAssertEqual(under?.values["target"], "6")
        XCTAssertEqual(a.findings.filter { $0.code == .goalUncovered }.map { $0.values["goal"] }, ["mob"])
    }

    func testAPushHeavyWeekAndNoSingleLegWorkAreNoted() {
        let week = [
            lift("a", on: .monday, [("noop:back-squat", hard(3)), ("noop:barbell-bench-press", hard(4)),
                                    ("noop:overhead-press", hard(3)), ("noop:lat-pulldown", hard(3))]),
            lift("b", on: .wednesday, [("noop:deadlift", hard(3)), ("noop:barbell-bench-press", hard(3))]),
            lift("c", on: .friday, [("noop:back-squat", hard(3)), ("noop:overhead-press", hard(3))]),
        ]
        let a = audit(plan(week, days: [.monday, .wednesday, .friday]))
        let uneven = a.findings.first { $0.code == .pushPullUneven }
        XCTAssertEqual(uneven?.severity, .info)
        XCTAssertEqual(uneven?.values["push"], "13")
        XCTAssertEqual(uneven?.values["pull"], "3")
        XCTAssertTrue(codes(a).contains(.noSingleLegWork))
        // A row and a split squat even it out.
        let even = week + [lift("d", on: .saturday, [("noop:barbell-row", hard(8)),
                                                       ("noop:bulgarian-split-squat", hard(3))])]
        let b = audit(plan(even, days: [.monday, .wednesday, .friday, .saturday]))
        XCTAssertFalse(codes(b).contains(.pushPullUneven))
        XCTAssertFalse(codes(b).contains(.noSingleLegWork))
    }

    func testRegionOverThePersonalTolerance() {
        let profile = AthleteProfile(volumeTolerance: [.chest: StudioEstimate(value: 4, low: 2, high: 8, basis: .personal)],
                                     computedFor: today)
        let a = audit(plan([lift("l", on: .monday, [("noop:barbell-bench-press", hard(6))])]), profile: profile)
        let f = a.findings.first { $0.code == .regionOverTolerance }
        XCTAssertEqual(f?.values["basis"], "personal")
        XCTAssertEqual(f?.values["value"], "6")
    }

    func testNoLighterWeekAfterSixWeeks() {
        let a = audit(plan(weeks: 8, [easyRun("r", on: .tuesday), easyRun("s", on: .thursday, minutes: 40)]))
        let f = a.findings.filter { $0.code == .noLighterWeek }
        XCTAssertEqual(f.map(\.weekIndex), [6])
        XCTAssertEqual(f.first?.values["weeks"], "8")
        XCTAssertFalse(codes(audit(plan(weeks: 6, [easyRun("r", on: .tuesday)]))).contains(.noLighterWeek))
    }

    func testLoadRampSteep() {
        let a = audit(plan(weeks: 2, [easyRun("r", on: .tuesday, minutes: 30)],
                           overrides: [1: [easyRun("r", on: .tuesday, minutes: 60)]]))
        XCTAssertEqual(a.findings.filter { $0.code == .loadRampSteep }.map(\.weekIndex), [1])
    }

    func testMonotonousWeeks() {
        let a = audit(plan(weeks: 4, [easyRun("r", on: .tuesday), easyRun("s", on: .thursday, minutes: 40)]))
        let f = a.findings.filter { $0.code == .monotonousWeek }
        XCTAssertEqual(f.map(\.weekIndex), [3])
        XCTAssertEqual(f.first?.values["effort"], "easy")
    }

    func testInterferenceOnTheSameDay() {
        let p = plan([lift("l", on: .tuesday, [("noop:barbell-bench-press", hard(3))], start: 7 * 60),
                      intervals("i", on: .tuesday, start: 10 * 60)])
        let f = audit(p).findings.filter { $0.code == .interferenceSameDay }
        XCTAssertEqual(f.map(\.sessionId), ["l"])
        XCTAssertEqual(f.first?.values["gapHours"], "3")
        let apart = plan([lift("l", on: .tuesday, [("noop:barbell-bench-press", hard(3))], start: 7 * 60),
                          intervals("i", on: .tuesday, start: 17 * 60)])
        XCTAssertFalse(codes(audit(apart)).contains(.interferenceSameDay))
    }

    func testNoRestDay() {
        let all = TrainingWeekday.allCases.map { easyRun("r\($0.rawValue)", on: $0) }
        XCTAssertEqual(audit(plan(all)).findings.filter { $0.code == .noRestDay }.map(\.weekIndex), [0])
        XCTAssertFalse(codes(audit(plan(Array(all.dropLast())))).contains(.noRestDay))
    }

    func testHeavyLegsToFailureWantSeventyTwoHoursBeforeAKeyRun() {
        func legs(rir: Double) -> StudioSession {
            lift("legs", on: .monday, [("noop:back-squat", hard(4, rir: rir)), ("noop:leg-press", hard(3, rir: rir))])
        }
        let key = intervals("i", on: .wednesday)
        // 48 hours: clear of the hard limit, inside the soft one for sets taken to failure.
        XCTAssertFalse(codes(audit(plan([legs(rir: 2), key]))).contains(.legsBeforeKeySession))
        let f = audit(plan([legs(rir: 0), key])).findings.first { $0.code == .legsBeforeKeySession }
        XCTAssertEqual(f?.severity, .notice)
        XCTAssertEqual(f?.values["limit"], "72")
        XCTAssertEqual(f?.values["hours"], "48")
    }
}
