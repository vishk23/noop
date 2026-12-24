import XCTest
@testable import StrandTraining

/// The Studio plan's coming weeks as `plannedDay` rows and logger routines (Training Studio).
final class StudioMaterializeTests: XCTestCase {
    private let planId = "P"

    private func strength(title: String = "Lower body") -> StudioSession {
        StudioSession(id: "s1", family: .strength, effort: .steady, title: title, weekday: .monday, minutes: 60,
                      content: .strength(StudioStrength(exercises: [
                          StudioExercise(id: "sq", exerciseId: "noop:squat", sets: [
                              StudioSet(kind: .warmup, repsMin: 8, weightKg: 40),
                              StudioSet(repsMin: 5, rir: 2, weightKg: 100, tempo: "3-1-1-0"),
                              StudioSet(repsMin: 5, rir: 2, weightKg: 100, tempo: "3-1-1-0"),
                              StudioSet(kind: .amrap, repsMin: 5, rir: 0, weightKg: 100),
                          ], restSeconds: 180, supersetGroup: 1),
                          StudioExercise(id: "row", exerciseId: "noop:row", sets: [StudioSet(repsMin: 10, repsMax: 12)],
                                         restSeconds: 90, supersetGroup: 1, note: "Pause at the top"),
                          StudioExercise(id: "plank", exerciseId: "noop:plank", sets: [StudioSet(durationS: 45)]),
                      ])))
    }

    private func run(title: String = "Easy run", minutes: Int = 40) -> StudioSession {
        StudioSession(id: "r1", family: .running, effort: .easy, title: title, weekday: .wednesday, minutes: minutes,
                      content: .endurance(StudioEndurance(steps: [
                          StudioStep(id: "w", role: .warmup, length: .seconds(600), target: .effort(.recovery)),
                          StudioStep(id: "m", role: .steady, length: .seconds(60 * (minutes - 20)), target: .effort(.easy)),
                          StudioStep(id: "c", role: .cooldown, length: .seconds(600), target: .effort(.recovery)),
                      ])))
    }

    private let rest = StudioSession(id: "x", family: .other, effort: .recovery, title: "Rest", weekday: .sunday,
                                     minutes: 0, content: .rest)

    private func plan(_ template: [StudioSession]? = nil, overrides: [Int: [StudioSession]] = [:]) -> StudioPlan {
        StudioPlan(id: planId, title: "Spring", goals: StudioGoalStack([]),
                   availability: StudioAvailability(days: [.init(weekday: .monday, minutes: 60)]),
                   setup: StudioSetup(), startDay: "2026-12-07",
                   phases: [StudioPhase(id: "base", kind: .base, weeks: 4, template: template ?? [strength(), run(), rest],
                                        growth: StudioGrowth(enduranceStep: 0.1, lighterEvery: 4, lighterShare: 0.5))],
                   overrides: overrides, createdAt: 1)
    }

    private func build(_ plan: StudioPlan, from week: Int = 0, weeks: Int = 3, existing: [PlannedDay] = [],
                       today: String = "2026-12-07", now: Int = 10) -> (upsert: [PlannedDay], deleteIds: [String]) {
        StudioMaterialize.plannedDays(plan: plan, fromWeek: week, weeks: weeks, existing: existing, today: today, now: now)
    }

    func testRowsCarryDeterministicIdsAndTheSession() throws {
        let first = build(plan())
        XCTAssertEqual(first.upsert.map(\.id), ["studio:P:0:s1", "studio:P:0:r1", "studio:P:1:s1", "studio:P:1:r1",
                                                "studio:P:2:s1", "studio:P:2:r1"], "rest makes no row")
        XCTAssertEqual(first.upsert.map(\.day), ["2026-12-07", "2026-12-09", "2026-12-14", "2026-12-16",
                                                 "2026-12-21", "2026-12-23"])
        XCTAssertEqual(build(plan()).upsert, first.upsert, "the same plan gives the same rows")
        let lift = first.upsert[0], easy = first.upsert[1]
        XCTAssertEqual(lift.source, .studio)
        XCTAssertEqual(lift.intent, .moderate)
        XCTAssertEqual(lift.family, .strength)
        XCTAssertEqual(lift.routineId, StudioMaterialize.routineId(planId: planId, week: 0, sessionId: "s1"))
        XCTAssertNil(lift.zone)
        XCTAssertEqual(easy.zone, 2)
        XCTAssertNil(easy.routineId)
        XCTAssertEqual(StudioMaterialize.session(of: easy)?.title, "Easy run")
        XCTAssertNotEqual(StudioMaterialize.routineId(planId: planId, week: 0, sessionId: "s1"),
                          StudioMaterialize.routineId(planId: planId, week: 1, sessionId: "s1"),
                          "a week's grown sets need their own routine")
    }

    func testTheWearersRowsStay() {
        let stored = build(plan()).upsert
        var done = stored[1]; done.status = .done; done.title = "What I ran"
        var skipped = stored[2]; skipped.status = .skipped
        var moved = stored[3]; moved.status = .moved; moved.day = "2026-12-17"; moved.movedFrom = "2026-12-16"
        let edited = plan([strength(title: "Legs"), run(title: "Easy jog"), rest])
        let result = build(edited, existing: [stored[0], done, skipped, moved, stored[4], stored[5]])
        XCTAssertEqual(result.upsert.map(\.id), ["studio:P:0:s1", "studio:P:2:s1", "studio:P:2:r1"])
        XCTAssertTrue(result.deleteIds.isEmpty)
    }

    func testAnEditChangesOnlyOpenRowsFromToday() {
        let stored = build(plan(), now: 5).upsert
        // Wednesday of week one: Monday's open row is in the past.
        let edited = plan([strength(title: "Legs"), run(title: "Easy jog"), rest])
        let result = build(edited, existing: stored, today: "2026-12-09", now: 20)
        XCTAssertEqual(result.upsert.map(\.id), ["studio:P:0:r1", "studio:P:1:s1", "studio:P:1:r1", "studio:P:2:s1",
                                                 "studio:P:2:r1"])
        XCTAssertTrue(result.upsert.allSatisfy { $0.createdAt == 5 && $0.updatedAt == 20 })
        XCTAssertEqual(result.upsert[1].title, "Legs")
        XCTAssertTrue(build(plan(), existing: stored, now: 30).upsert.isEmpty, "an unchanged plan writes nothing")
    }

    func testARemovedSessionLeavesOpenFutureRowsOnly() {
        let stored = build(plan()).upsert
        var done = stored[1]; done.status = .done
        let result = build(plan([strength(), rest]), existing: [stored[0], done] + stored.dropFirst(2),
                           today: "2026-12-07")
        XCTAssertTrue(result.upsert.isEmpty)
        XCTAssertEqual(result.deleteIds, ["studio:P:1:r1", "studio:P:2:r1"], "the done run stays")
        // Rows of another plan are not this plan's to remove.
        let other = PlannedDay(id: "studio:Q:0:r1", day: "2026-12-09", source: .studio, intent: .easy, title: "Q",
                               createdAt: 1, updatedAt: 1)
        XCTAssertTrue(build(plan(), existing: stored + [other]).deleteIds.isEmpty)
    }

    func testTheGrowthRuleShowsInTheMinutes() {
        let runs = build(plan(), weeks: 4).upsert.filter { $0.family == .running }
        XCTAssertEqual(runs.map(\.durationMin), [40, 44, 48, 20], "10 % a week, half in the fourth (lighter) week")
    }

    func testTheLighterWeekTrimsWorkingSets() throws {
        let row = try XCTUnwrap(build(plan(), from: 3, weeks: 1).upsert.first { $0.family == .strength })
        XCTAssertEqual(row.durationMin, 30)
        let session = try XCTUnwrap(StudioMaterialize.session(of: row))
        let routine = try XCTUnwrap(StudioMaterialize.routine(for: session, planId: planId, week: 3, now: 1))
        XCTAssertEqual(routine.exercises[0].sets.map(\.phase), [.warmup, .work, .work], "three working sets to two")
    }

    func testOverridesWin() {
        let race = StudioSession(id: "o1", family: .running, effort: .threshold, title: "Test run", weekday: .tuesday,
                                 minutes: 30, content: .endurance(StudioEndurance(steps: [])))
        let rows = build(plan(overrides: [1: [race]])).upsert.filter { $0.day >= "2026-12-14" && $0.day < "2026-12-21" }
        XCTAssertEqual(rows.map(\.id), ["studio:P:1:o1"])
        XCTAssertEqual(rows.first?.intent, .hard)
        XCTAssertEqual(rows.first?.zone, 4)
    }

    func testTheRoutineRunsTheSessionWithStableIds() throws {
        let routine = try XCTUnwrap(StudioMaterialize.routine(for: strength(), planId: planId, week: 0, now: 7))
        XCTAssertEqual(routine, StudioMaterialize.routine(for: strength(), planId: planId, week: 0, now: 7),
                       "rebuilding gives the same routine, set and superset ids included")
        XCTAssertEqual(routine.id, StudioMaterialize.routineId(planId: planId, week: 0, sessionId: "s1"))
        XCTAssertEqual(routine.programId, StudioMaterialize.programId(planId: planId))
        XCTAssertEqual(routine.title, "Lower body")
        let squat = routine.exercises[0], row = routine.exercises[1], plank = routine.exercises[2]
        XCTAssertNotNil(squat.supersetId)
        XCTAssertEqual(squat.supersetId, row.supersetId)
        XCTAssertNil(plank.supersetId)
        XCTAssertEqual(squat.restSeconds, 180)
        XCTAssertEqual(row.note, "Pause at the top")
        XCTAssertEqual(squat.sets.map(\.phase), [.warmup, .work, .work, .work])
        XCTAssertEqual(squat.sets.map(\.intensifier), [.none, .none, .none, .amrap])
        XCTAssertEqual(squat.sets[1].targetWeightKg, 100)
        XCTAssertEqual(squat.sets[1].tempo, "3-1-1-0")
        XCTAssertEqual(squat.sets[1].targetRIR, 2)
        XCTAssertEqual(row.sets[0].repsMax, 12)
        XCTAssertEqual(plank.sets[0].targetDurationS, 45)
        XCTAssertNil(plank.sets[0].targetWeightKg)
        XCTAssertNil(StudioMaterialize.routine(for: run(), planId: planId, week: 0, now: 7))

        let rows = build(plan()).upsert
        XCTAssertEqual(StudioMaterialize.routines(for: rows, planId: planId, now: 7).map(\.id),
                       [0, 1, 2].map { StudioMaterialize.routineId(planId: planId, week: $0, sessionId: "s1") })
    }
    func testEachStrengthSessionStartsItsOwnRoutine() throws {
        var second = strength(title: "Upper body")
        second = StudioSession(id: "s2", family: .strength, effort: second.effort, title: second.title,
                               weekday: .monday, minutes: second.minutes, content: second.content)
        let routines = [second, strength()].compactMap {
            StudioMaterialize.routine(for: $0, planId: planId, week: 1, now: 10)
        }
        XCTAssertEqual(routines.count, 2)
        let first = try XCTUnwrap(StudioMaterialize.routine(of: strength(), planId: planId, week: 1, among: routines))
        XCTAssertEqual(first.id, StudioMaterialize.routineId(planId: planId, week: 1, sessionId: "s1"),
                       "the first session finds its own routine though the other one comes first in the list")
        XCTAssertEqual(StudioMaterialize.routine(of: second, planId: planId, week: 1, among: routines)?.id,
                       StudioMaterialize.routineId(planId: planId, week: 1, sessionId: "s2"))
        XCTAssertNil(StudioMaterialize.routine(of: strength(), planId: planId, week: 2, among: routines),
                     "another week's routine is missing, so nothing starts")
    }
    func testAGoalLiftFindsTheWearersOneRepMaxByIdentity() throws {
        let catalog = PlanSolverTests.library
        let bench = try XCTUnwrap(catalog.first { $0.id == "noop:barbell-bench-press" })
        let estimate = StudioEstimate(value: 100, basis: .personal, observations: 1)
        let keyed = AthleteProfile(oneRepMax: [ExerciseIdentity.key(bench): estimate], computedFor: "2026-12-07")
        XCTAssertEqual(keyed.oneRepMax(ofExercise: bench.id, catalog: catalog), estimate)
        XCTAssertNil(keyed.oneRepMax(ofExercise: bench.id, catalog: []))
        let byId = AthleteProfile(oneRepMax: [bench.id: estimate], computedFor: "2026-12-07")
        XCTAssertEqual(byId.oneRepMax(ofExercise: bench.id, catalog: []), estimate, "an id key still reads directly")
        XCTAssertEqual(ExerciseIdentity.exercise(forKey: ExerciseIdentity.key(bench), in: catalog)
            .map(ExerciseIdentity.key), ExerciseIdentity.key(bench), "a key names a catalogue exercise for the screen")
        XCTAssertNil(ExerciseIdentity.exercise(forKey: "title:nosuchlift", in: catalog))
    }
}
