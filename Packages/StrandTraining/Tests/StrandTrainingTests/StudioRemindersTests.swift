import XCTest
@testable import StrandTraining

/// Reminders of planned Studio sessions (round-2 plan A.7).
final class StudioRemindersTests: XCTestCase {
    private func session(_ id: String, _ day: TrainingWeekday, start: Int? = nil) -> StudioSession {
        var s = StudioSession(id: id, family: .running, effort: .easy, title: "Run \(id)", weekday: day, minutes: 40,
                              content: .endurance(StudioEndurance(steps: [])))
        s.startMinute = start
        return s
    }

    private func plan(times: [TrainingWeekday: Int] = [:], preferred: Int? = nil) -> StudioPlan {
        var p = StudioPlan(id: "P", title: "T", goals: StudioGoalStack([]),
                           availability: StudioAvailability(days: [.init(weekday: .tuesday, minutes: 60,
                                                                         preferredStart: preferred)]),
                           setup: StudioSetup(), startDay: "2026-12-14",
                           phases: [StudioPhase(kind: .base, weeks: 2, template: [])], createdAt: 0)
        p.intention = StudioIntention(times: times, place: .gym)
        return p
    }

    // 2026-12-14 is a Monday.
    private func row(_ s: StudioSession, day: String, status: PlannedDay.Status = .planned) -> PlannedDay {
        var r = StudioMaterialize.row(for: s, day: day, planId: "P", week: 0, now: 0)!
        r.status = status
        return r
    }

    func testAnsweredRowsGiveNoReminder() {
        let rows = [row(session("a", .monday), day: "2026-12-14", status: .done),
                    row(session("b", .wednesday), day: "2026-12-16", status: .skipped),
                    row(session("c", .friday), day: "2026-12-18")]
        let notes = StudioReminders.plan(rows: rows, plan: plan(times: [.monday: 1080, .wednesday: 1080, .friday: 1080]),
                                         today: "2026-12-14")
        XCTAssertEqual(notes.map(\.day), ["2026-12-18"])
        XCTAssertEqual(notes.first?.minute, 1050)
        XCTAssertEqual(notes.first?.place, .gym)
        XCTAssertEqual(notes.first?.id, "studio-remind:studio:P:0:c")
    }

    func testOnePerDayForTheFirstSession() {
        let rows = [row(session("late", .monday, start: 1100), day: "2026-12-14"),
                    row(session("early", .monday, start: 400 + 60), day: "2026-12-14")]
        let notes = StudioReminders.plan(rows: rows, plan: plan(), today: "2026-12-14")
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(notes.first?.sessionTitle, "Run early")
    }

    func testQuietHoursClampTheNote() {
        let rows = [row(session("dawn", .monday, start: 6 * 60), day: "2026-12-14"),
                    row(session("night", .tuesday, start: 23 * 60), day: "2026-12-15")]
        let notes = StudioReminders.plan(rows: rows, plan: plan(), today: "2026-12-14")
        XCTAssertEqual(notes.map(\.minute), [StudioReminders.earliestMinute, StudioReminders.latestMinute])
    }

    func testWithoutAnyTimeThereIsNoReminder() {
        let rows = [row(session("a", .monday), day: "2026-12-14")]
        XCTAssertTrue(StudioReminders.plan(rows: rows, plan: plan(), today: "2026-12-14").isEmpty)
        // The chain: the availability's preferred start, then the athlete model's usual start.
        let tuesday = [row(session("b", .tuesday), day: "2026-12-15")]
        XCTAssertEqual(StudioReminders.plan(rows: tuesday, plan: plan(preferred: 1000), today: "2026-12-14")
                        .first?.sessionMinute, 1000)
        var profile = AthleteProfile(computedFor: "2026-12-14")
        profile.usualStartByWeekday = [.monday: 720]
        XCTAssertEqual(StudioReminders.plan(rows: rows, plan: plan(), profile: profile, today: "2026-12-14")
                        .first?.sessionMinute, 720)
    }

    func testAMovedRowFollowsItsDay() {
        var moved = row(session("a", .monday), day: "2026-12-14")
        moved.day = "2026-12-17"; moved.status = .moved; moved.movedFrom = "2026-12-14"
        let notes = StudioReminders.plan(rows: [moved], plan: plan(times: [.monday: 600, .thursday: 1080]),
                                         today: "2026-12-14")
        XCTAssertEqual(notes.map(\.day), ["2026-12-17"])
        XCTAssertEqual(notes.first?.sessionMinute, 1080)
    }

    func testAPassedNoteOfTodayAndRowsOutsideTheWindowAreLeftOut() {
        let rows = [row(session("a", .monday), day: "2026-12-14"), row(session("b", .monday), day: "2026-12-21"),
                    row(session("c", .sunday), day: "2026-12-13")]
        let notes = StudioReminders.plan(rows: rows, plan: plan(times: [.monday: 600, .sunday: 600]),
                                         today: "2026-12-14", nowMinute: 700)
        XCTAssertTrue(notes.isEmpty)
    }

    func testThePlanKeepsItsIntentionThroughCoding() throws {
        let p = plan(times: [.friday: 1080])
        let back = try JSONDecoder().decode(StudioPlan.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.intention, p.intention)
    }
}
