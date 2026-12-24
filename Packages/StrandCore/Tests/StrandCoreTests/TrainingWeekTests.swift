import XCTest
import StrandAnalytics
import StrandTraining
@testable import StrandCore

/// The one week the planned week strip and the coming-load calendar both read (Training Load plan Q76).
final class TrainingWeekTests: XCTestCase {
    private let today = "2026-12-02"    // a Wednesday

    private func cardioHistory() -> [String: Double] {
        var byDay: [String: Double] = [:]
        for offset in 0..<70 { byDay[PlannedWeek.addDays("2026-09-23", offset)] = 30 }
        return byDay
    }

    func testTheWeekCarriesPlanDoneLoadsUsualAndEnough() {
        let routine = TrainingRoutine(title: "Push", createdAt: 1, updatedAt: 1)
        let plan = TrainingPlan(routines: [routine], schedule: [.friday: [routine.id]])
        let walk = PlannedDay(id: "w", day: "2026-12-01", source: .walkPlan, intent: .easy, family: .walking,
                              title: "Walk", createdAt: 1, updatedAt: 1)
        let planned = PlannedWeek.resolve(containing: today, weekStart: .monday, plan: plan, entries: [walk], today: today)
        var cardio = cardioHistory()
        cardio["2026-12-01"] = 45
        let unknown: Set<String> = ["2026-11-30"]
        let activity = LaneActivity(sessionsByDay: cardio.mapValues { _ in 1 }, minutesByDay: cardio.mapValues { _ in 40 })
        let readingDay = TrainingWeek.readingDay(weekStart: planned.start, today: today, hasActivityToday: false)
        XCTAssertEqual(readingDay, "2026-12-01")
        let cardioReading = LaneEngine.reading(dailyByDay: cardio, unknownDays: unknown, activity: activity,
                                               lane: .cardio, through: readingDay)
        let strengthReading = LaneEngine.reading(dailyByDay: [:], activity: .none, lane: .strength, through: readingDay)
        let session = TrainingWeek.Session(id: "s1", day: "2026-12-01", lane: .cardio, sport: "Walking",
                                           startTs: 100, minutes: 50, load: 45)
        let enough = EnoughWeek(start: "2026-11-30", equivalentMinutes: 80, everydayMinutes: 10, ratedMinutes: 0,
                                strengthDays: 0, target: .guideline, isComplete: false)
        let week = TrainingWeek.build(planned: planned, today: today, sessions: [session], strengthByDay: [:],
                                      cardioByDay: cardio, cardioUnknownDays: unknown,
                                      activeMinutes: ["2026-12-01": ActiveMinutesDay(sessionModerate: 30,
                                                                                     sessionVigorous: 5)],
                                      strengthReading: strengthReading, cardioReading: cardioReading,
                                      enough: enough)
        XCTAssertEqual(week.start, "2026-11-30")
        XCTAssertEqual(week.days.count, 7)
        let monday = week.days[0], tuesday = week.days[1], wednesday = week.days[2], friday = week.days[4]
        XCTAssertNil(monday.cardioLoad, "a day the heart rate could not price stays unknown, never zero")
        XCTAssertEqual(tuesday.cardioLoad, 45)
        XCTAssertEqual(tuesday.whoMinutes, 40)
        XCTAssertEqual(tuesday.done.map(\.id), ["s1"])
        XCTAssertEqual(tuesday.primary?.id, "w")
        XCTAssertTrue(wednesday.isToday)
        XCTAssertNil(wednesday.whoMinutes, "a day not scored has no minutes rather than zero")
        XCTAssertTrue(friday.isFuture)
        XCTAssertNil(friday.cardioLoad)
        XCTAssertEqual(friday.primary?.title, "Push")
        XCTAssertEqual(week.cardio.band, cardioReading.band, "the usual is the page's own reading")
        XCTAssertNotNil(week.cardio.usualLowPerDay)
        XCTAssertLessThan(week.cardio.usualLowPerDay!, week.cardio.usualHighPerDay!)
        XCTAssertEqual(week.strength.guardState, strengthReading.guardState)
        XCTAssertEqual(week.enough, enough)
    }

    func testEnoughOfAnotherWeekIsNotShown() {
        let planned = PlannedWeek.resolve(containing: today, weekStart: .monday, plan: TrainingPlan(), entries: [], today: today)
        let reading = LaneEngine.reading(dailyByDay: [:], activity: .none, lane: .cardio, through: today)
        let other = EnoughWeek(start: "2026-11-23", equivalentMinutes: 80, everydayMinutes: 0, ratedMinutes: 0,
                               strengthDays: 0, target: .guideline, isComplete: true)
        let week = TrainingWeek.build(planned: planned, today: today, sessions: [], strengthByDay: [:],
                                      cardioByDay: [:], cardioUnknownDays: [], activeMinutes: [:],
                                      strengthReading: reading, cardioReading: reading, enough: other)
        XCTAssertNil(week.enough)
    }

    func testAPastWeekIsReadThroughItsLastDay() {
        XCTAssertEqual(TrainingWeek.readingDay(weekStart: "2026-11-16", today: today, hasActivityToday: true),
                       "2026-11-22")
        XCTAssertEqual(TrainingWeek.readingDay(weekStart: "2026-11-30", today: today, hasActivityToday: true), today)
        XCTAssertEqual(TrainingWeek.readingDay(weekStart: "2026-12-07", today: today, hasActivityToday: false),
                       "2026-12-01")
    }

    func testDayMinutesAddUpToTheEnoughTotal() {
        let planned = PlannedWeek.resolve(containing: today, weekStart: .monday, plan: TrainingPlan(), entries: [],
                                          today: today)
        let reading = LaneEngine.reading(dailyByDay: [:], activity: .none, lane: .cardio, through: today)
        // The stored series says 35 on Tuesday, but "enough?" counted 50 there (a watch trace while the strap was
        // off): the day shows what "enough?" counted, and the days add up to its total.
        let enough = EnoughWeek(start: "2026-11-30", equivalentMinutes: 80, everydayMinutes: 0, ratedMinutes: 0,
                                strengthDays: 0, target: .guideline, isComplete: false,
                                minutesByDay: ["2026-11-30": 30, "2026-12-01": 50, "2026-12-02": 0])
        let week = TrainingWeek.build(planned: planned, today: today, sessions: [], strengthByDay: [:],
                                      cardioByDay: [:], cardioUnknownDays: [],
                                      activeMinutes: ["2026-12-01": ActiveMinutesDay(sessionModerate: 35)],
                                      strengthReading: reading, cardioReading: reading, enough: enough)
        XCTAssertEqual(week.days[1].whoMinutes, 50)
        XCTAssertEqual(week.days.compactMap(\.whoMinutes).reduce(0, +), enough.equivalentMinutes)
    }
}
