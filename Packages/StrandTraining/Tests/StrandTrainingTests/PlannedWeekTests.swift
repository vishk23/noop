import XCTest
@testable import StrandTraining

final class PlannedWeekTests: XCTestCase {
    private let push = TrainingRoutine(title: "Push", createdAt: 1, updatedAt: 1)
    private let legs = TrainingRoutine(title: "Legs", createdAt: 2, updatedAt: 2)

    private func coach(_ id: String, day: String, intent: PlannedDay.Intent = .easy,
                       family: PlannedDay.Family? = .walking, status: PlannedDay.Status = .planned,
                       createdAt: Int = 10) -> PlannedDay {
        PlannedDay(id: id, day: day, source: .coach, intent: intent, family: family, title: "Walk",
                   status: status, createdAt: createdAt, updatedAt: createdAt)
    }

    func testDayArithmeticAndWeekdays() {
        XCTAssertEqual(PlannedWeek.weekday(of: "2026-11-30"), .monday)
        XCTAssertEqual(PlannedWeek.weekday(of: "2026-11-29"), .sunday)
        XCTAssertEqual(PlannedWeek.addDays("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(PlannedWeek.addDays("2028-03-01", -1), "2028-02-29")
        XCTAssertEqual(PlannedWeek.dayNumber("1970-01-01"), 0)
    }

    func testTheBoardColumnsFollowTheWeekStart() {
        XCTAssertEqual(TrainingWeekStart.monday.weekdays.first, .monday)
        XCTAssertEqual(TrainingWeekStart.sunday.weekdays.first, .sunday)
        XCTAssertEqual(TrainingWeekStart.sunday.weekdays.last, .saturday)
        XCTAssertEqual(Set(TrainingWeekStart.sunday.weekdays).count, 7)
    }

    func testWeekStartHonoursTheSetting() {
        // 2026-12-02 is a Wednesday.
        XCTAssertEqual(PlannedWeek.weekStart(containing: "2026-12-02", weekStart: .monday), "2026-11-30")
        XCTAssertEqual(PlannedWeek.weekStart(containing: "2026-12-02", weekStart: .sunday), "2026-11-29")
        XCTAssertEqual(PlannedWeek.weekStart(containing: "2026-11-29", weekStart: .sunday), "2026-11-29")
        XCTAssertEqual(PlannedWeek.weekStart(containing: "2026-11-29", weekStart: .monday), "2026-11-23")
    }

    func testUnionOfScheduleOverridesAndDatedEntries() {
        let plan = TrainingPlan(routines: [push, legs], schedule: [.monday: [push.id], .wednesday: [legs.id]],
                                overrides: [TrainingDayOverride(day: "2026-12-02", isRest: true),
                                            TrainingDayOverride(day: "2026-12-03", routineIds: [legs.id])])
        let entries = [coach("a", day: "2026-11-30"),
                       coach("b", day: "2026-12-01", status: .proposed),
                       coach("c", day: "2026-12-01", status: .declined),
                       PlannedDay(id: "w", day: "2026-12-04", source: .walkPlan, intent: .easy, family: .walking,
                                  title: "Walk plan", createdAt: 5, updatedAt: 5)]
        let week = PlannedWeek.resolve(containing: "2026-12-02", weekStart: .monday, plan: plan, entries: entries,
                                       today: "2026-11-30")
        XCTAssertEqual(week.start, "2026-11-30")
        XCTAssertEqual(week.days.map(\.day).first, "2026-11-30")
        XCTAssertEqual(week.days.count, 7)
        // Monday: the coach entry reads before the routine.
        XCTAssertEqual(week.days[0].items.map(\.source), [.coach, .routine])
        XCTAssertEqual(week.days[0].primary?.id, "a")
        // Tuesday: a suggestion nobody agreed to and a decline are not on the plan.
        XCTAssertTrue(week.days[1].items.isEmpty)
        // Wednesday: the rest override removes the weekday's routine.
        XCTAssertTrue(week.days[2].items.isEmpty)
        XCTAssertTrue(week.days[2].isRestOverride)
        // Thursday: an override places a routine on a day without one.
        XCTAssertEqual(week.days[3].items.map(\.title), ["Legs"])
        XCTAssertEqual(week.days[3].primary?.routineId, legs.id)
        XCTAssertEqual(week.days[4].items.map(\.source), [.walkPlan])
    }

    func testRoutineRunTodayIsDoneAndNoLongerPrimary() {
        let plan = TrainingPlan(routines: [push], schedule: [.monday: [push.id]])
        let workout = NativeWorkout(id: UUID(), title: "Push", startedAt: 0, endedAt: 60, plannedDay: "2026-11-30",
                                    routineIds: [push.id], exercises: [], tracker: nil)
        let week = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan, entries: [],
                                       workouts: [workout], today: "2026-11-30")
        XCTAssertEqual(week.days[0].items.first?.status, .done)
        XCTAssertNil(week.days[0].primary)
    }

    /// L6: a plan's session can be skipped ahead of time with a reason, and a session done after all reads as done.
    func testASkippedRoutineKeepsItsReasonAndADoneOneWins() {
        let plan = TrainingPlan(routines: [push], schedule: [.wednesday: [push.id]])
        let before = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan, entries: [],
                                         today: "2026-11-30")
        guard let item = before.days[2].items.first else { return XCTFail("Wednesday holds push") }
        XCTAssertEqual(item.status, .planned)
        let mark = PlannedWeek.skipMark(item, reason: .travel, now: 5)
        let skipped = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan, entries: [mark],
                                          today: "2026-11-30")
        XCTAssertEqual(skipped.days[2].items.first?.status, .skipped)
        XCTAssertEqual(skipped.days[2].items.first?.skipReason, "travel")
        XCTAssertNil(skipped.days[2].primary)
        let workout = NativeWorkout(id: UUID(), title: "Push", startedAt: 0, endedAt: 60, plannedDay: "2026-12-02",
                                    routineIds: [push.id], exercises: [], tracker: nil)
        let done = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan, entries: [mark],
                                       workouts: [workout], today: "2026-12-02")
        XCTAssertEqual(done.days[2].items.first?.status, .done)
        XCTAssertEqual(done.days[2].items.count, 1, "the mark is laid over the day, never shown as its own entry")
    }

    func testCoachFirstElseRoutine() {
        let plan = TrainingPlan(routines: [push], schedule: [.monday: [push.id]])
        let done = coach("done", day: "2026-11-30", status: .done)
        let week = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan, entries: [done],
                                       today: "2026-11-30")
        XCTAssertEqual(week.days[0].primary?.source, .routine, "a finished coach session gives way to the routine")
    }

    func testDietTrainingDaysByFamilyAndIntent() {
        let strength = coach("s", day: "2026-11-30", intent: .moderate, family: .strength)
        let hardRun = coach("h", day: "2026-12-01", intent: .hard, family: .running)
        let easyWalk = coach("e", day: "2026-12-02", intent: .easy, family: .walking)
        let skipped = coach("k", day: "2026-12-03", intent: .hard, family: .running, status: .skipped)
        let mobility = coach("m", day: "2026-12-04", intent: .mobility, family: .strength)
        XCTAssertTrue(strength.isTrainingDayForDiet)
        XCTAssertTrue(hardRun.isTrainingDayForDiet)
        XCTAssertFalse(easyWalk.isTrainingDayForDiet)
        XCTAssertFalse(skipped.isTrainingDayForDiet)
        XCTAssertFalse(mobility.isTrainingDayForDiet)
        let plan = TrainingPlan(routines: [push], schedule: [.saturday: [push.id]])
        let week = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan,
                                       entries: [strength, hardRun, easyWalk, skipped, mobility], today: "2026-11-30")
        XCTAssertEqual(week.days.filter(\.isTrainingDayForDiet).map(\.day),
                       ["2026-11-30", "2026-12-01", "2026-12-05"])
    }

    func testDietCountsPastStudioDaysOnlyWhenDoneAndRoutinesOnlyAhead() {
        func studio(_ day: String, _ status: PlannedDay.Status) -> PlannedDay {
            PlannedDay(id: day, day: day, source: .studio, intent: .hard, family: .running, title: "Tempo",
                       status: status, createdAt: 0, updatedAt: 0)
        }
        XCTAssertFalse(studio("2026-11-28", .planned).countsForDiet(today: "2026-11-30"))
        XCTAssertTrue(studio("2026-11-28", .done).countsForDiet(today: "2026-11-30"))
        XCTAssertTrue(studio("2026-12-02", .planned).countsForDiet(today: "2026-11-30"))
        let routine = PlannedDay(id: "r", day: "2026-12-02", source: .routine, intent: .moderate, family: .strength,
                                 title: "Push", status: .planned, createdAt: 0, updatedAt: 0)
        XCTAssertTrue(routine.countsForDiet(today: "2026-11-30"))
        XCTAssertFalse(routine.countsForDiet(today: "2026-12-03"))
        XCTAssertFalse(routine.countsForDiet(today: "2026-11-30", activatedOn: "2026-12-05"))
    }

    func testMobilityPlanRoutinesAreMobility() {
        let programId = UUID()
        var stretch = TrainingRoutine(title: "Stretch", createdAt: 1, updatedAt: 1)
        stretch.programId = programId
        let plan = TrainingPlan(routines: [stretch], schedule: [.monday: [stretch.id]])
        let week = PlannedWeek.resolve(containing: "2026-11-30", weekStart: .monday, plan: plan,
                                       programKinds: [programId: .mobility], entries: [], today: "2026-11-30")
        XCTAssertEqual(week.days[0].items.first?.intent, .mobility)
        XCTAssertEqual(week.days[0].items.first?.family, .mobility)
        XCTAssertFalse(week.days[0].isTrainingDayForDiet)
    }

    func testAPastRoutineNothingWasRunFromIsMissedNotOpen() {
        let plan = TrainingPlan(routines: [push], schedule: [.monday: [push.id], .friday: [push.id]])
        let week = PlannedWeek.resolve(containing: "2026-12-02", weekStart: .monday, plan: plan, entries: [],
                                       today: "2026-12-02")
        XCTAssertEqual(week.days[0].items.first?.status, .skipped, "Monday is over and nothing was run")
        XCTAssertNil(week.days[0].primary, "a missed routine is no longer to do")
        XCTAssertEqual(week.days[4].items.first?.status, .planned, "Friday is still ahead")
    }
}
