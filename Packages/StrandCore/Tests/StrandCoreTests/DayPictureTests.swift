import Foundation
import XCTest
import WhoopStore
@testable import StrandCore

/// The day in words for the coach's memory (`DayPicture`): each part against the wearer's own usual, words only.
final class DayPictureTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    private func key(_ offset: Int) -> String {
        let start = calendar.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        return DayPicture.formatter(calendar).string(from: calendar.date(byAdding: .day, value: offset, to: start)!)
    }

    private func ts(_ offset: Int, hour: Int) -> Int {
        let start = calendar.date(from: DateComponents(year: 2026, month: 9, day: 1, hour: hour))!
        return Int(calendar.date(byAdding: .day, value: offset, to: start)!.timeIntervalSince1970)
    }

    /// A steady usual with a little spread, so a clear outlier is notable and a value near the middle is not. Days
    /// from 60 on are the days under test and sit in the middle of that usual.
    private func usualRow(_ offset: Int, sleep: Double? = nil, recovery: Double? = nil, disturbances: Int? = nil,
                          hrv: Double? = nil, skin: Double? = nil, strain: Double? = nil,
                          steps: Int? = nil) -> DailyMetric {
        let wobble = offset >= 60 ? 0 : Double((offset % 5 + 5) % 5) - 2
        return DailyMetric(day: key(offset), totalSleepMin: sleep ?? 450 + wobble * 10, efficiency: 0.9,
                           deepMin: 90 + wobble * 2, remMin: 100, lightMin: 260,
                           disturbances: disturbances ?? 6 + Int(wobble), restingHr: 52 + Int(wobble),
                           avgHrv: hrv ?? 70 + wobble * 3, recovery: recovery ?? 65 + wobble * 4,
                           strain: strain ?? 10 + wobble, exerciseCount: 0,
                           skinTempDevC: skin ?? wobble * 0.05, respRateBpm: 15 + wobble * 0.2,
                           steps: steps ?? 8_000 + Int(wobble) * 500)
    }

    private func history(_ count: Int = 60) -> [DailyMetric] { (0..<count).map { usualRow($0) } }

    private func picture(_ rows: [DailyMetric], day: Int = 60, workouts: [WorkoutRow] = [],
                         journal: [JournalEntry] = []) -> String? {
        DayPicture.pictures(rows: rows, workouts: workouts, journal: journal, from: key(day), to: key(day),
                            calendar: calendar).first?.text
    }

    func testAShortRestlessNightWithLowChargeIsSaidInWords() throws {
        let text = try XCTUnwrap(picture(history() + [usualRow(60, sleep: 330, recovery: 30, disturbances: 14,
                                                                hrv: 50)]))
        XCTAssertTrue(text.hasPrefix("\(key(60)) (Saturday)."), text)
        XCTAssertTrue(text.contains("Night: a short night, restless, HRV below usual."), text)
        XCTAssertTrue(text.contains("Charge low."), text)
        XCTAssertFalse(text.contains("330"), "no figures in the memory text: \(text)")
        XCTAssertFalse(text.contains("30"), text)
    }

    func testAnOrdinaryDayStaysOrdinary() throws {
        let text = try XCTUnwrap(picture(history() + [usualRow(60, sleep: 450, recovery: 65, hrv: 70)]))
        XCTAssertTrue(text.contains("Night: a night of usual length."), text)
        XCTAssertTrue(text.contains("Charge medium."), text)
        XCTAssertTrue(text.contains("No workout."), text)
        XCTAssertFalse(text.contains("Unusual"), text)
        XCTAssertFalse(text.contains("Journal"), text)
    }

    func testWithoutEnoughHistoryNothingIsCompared() throws {
        let text = try XCTUnwrap(picture(history(10).map { $0 } + [usualRow(60, sleep: 200, recovery: 10)]))
        XCTAssertTrue(text.contains("Night: a night."), text)
        XCTAssertTrue(text.contains("Charge low."), "Charge has fixed bands and needs no usual: \(text)")
    }

    func testTheUsualIsOnlyTheSixtyDaysBefore() throws {
        // Long nights long ago, short ones in the window: a 450-minute night is long against the window.
        let old = (0..<40).map { usualRow($0 - 100, sleep: 540) }
        let window = (0..<60).map { usualRow($0, sleep: 380 + Double($0 % 5) * 5) }
        let text = try XCTUnwrap(picture(old + window + [usualRow(60, sleep: 450)]))
        XCTAssertTrue(text.contains("a long night"), text)
    }

    func testWorkoutsAreNamedWithTheirPartOfTheDayAndGuessesAreLeftOut() throws {
        let workouts = [
            WorkoutRow(startTs: ts(60, hour: 18), endTs: ts(60, hour: 19), sport: "Running", source: "apple-health",
                       durationS: 3_600, energyKcal: nil, avgHr: 140, maxHr: nil, strain: nil, distanceM: nil,
                       zonesJSON: nil, notes: nil, steps: nil),
            WorkoutRow(startTs: ts(60, hour: 7), endTs: ts(60, hour: 8), sport: "Strength", source: "manual",
                       durationS: 3_600, energyKcal: nil, avgHr: 110, maxHr: nil, strain: nil, distanceM: nil,
                       zonesJSON: nil, notes: nil, steps: nil),
            WorkoutRow(startTs: ts(60, hour: 13), endTs: ts(60, hour: 14), sport: "Activity",
                       source: "my-whoop-noop", durationS: 3_600, energyKcal: nil, avgHr: 120,
                       maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil),
        ]
        let text = try XCTUnwrap(picture(history() + [usualRow(60)], workouts: workouts))
        XCTAssertTrue(text.contains("Training: Strength in the morning, Running in the evening."), text)
        XCTAssertFalse(text.contains("Activity"), text)
        XCTAssertFalse(text.contains("No workout"), text)
    }

    /// Found on the owner's data: a Charge of 22 after a run of poor weeks read as "usual" against the spread.
    func testChargeKeepsItsFixedBandsAfterARunOfPoorWeeks() throws {
        let poor = (0..<60).map { usualRow($0, recovery: Double(15 + ($0 % 5) * 10)) }
        let text = try XCTUnwrap(picture(poor + [usualRow(60, recovery: 22)]))
        XCTAssertTrue(text.contains("Charge low."), text)
        let high = try XCTUnwrap(picture(poor + [usualRow(60, recovery: 67)]))
        XCTAssertTrue(high.contains("Charge high."), high)
        let middle = try XCTUnwrap(picture(poor + [usualRow(60, recovery: 34)]))
        XCTAssertTrue(middle.contains("Charge medium."), middle)
    }

    /// Also found on the owner's data: five walks in a day were five entries.
    func testRepeatedSessionsOfOneSportAreOneEntry() throws {
        func walk(_ hour: Int, _ sport: String = "Walking") -> WorkoutRow {
            WorkoutRow(startTs: ts(60, hour: hour), endTs: ts(60, hour: hour) + 1_200, sport: sport,
                       source: "apple-health", durationS: 1_200, energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil,
                       distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        }
        let text = try XCTUnwrap(picture(history() + [usualRow(60)],
                                         workouts: [walk(7), walk(9), walk(14), walk(15, "Strength Training"),
                                                    walk(16), walk(19), walk(20)]))
        XCTAssertTrue(text.contains("Training: Walking in the morning, afternoon and evening, "
                                    + "Strength Training in the afternoon."), text)
    }

    func testTheJournalKeepsWhatIsNewsAndLeavesDailyHabitsOut() throws {
        var journal: [JournalEntry] = []
        for offset in 0..<60 {
            journal.append(JournalEntry(day: key(offset), question: "Took vitamin D", answeredYes: true, notes: nil))
            journal.append(JournalEntry(day: key(offset), question: "Alcohol", answeredYes: offset % 10 == 0,
                                        notes: nil))
        }
        journal += [JournalEntry(day: key(60), question: "Took vitamin D", answeredYes: true, notes: nil),
                    JournalEntry(day: key(60), question: "Alcohol", answeredYes: true, notes: nil),
                    JournalEntry(day: key(60), question: "Late meal", answeredYes: true, notes: nil),
                    JournalEntry(day: key(60), question: "Late meal", answeredYes: true, notes: nil),
                    JournalEntry(day: key(60), question: "Sauna", answeredYes: false, notes: nil)]
        let text = try XCTUnwrap(picture(history() + [usualRow(60)], journal: journal))
        XCTAssertTrue(text.contains("Journal: Late meal, Alcohol."), "the rarest first: \(text)")
        XCTAssertFalse(text.contains("vitamin D"), text)
        XCTAssertFalse(text.contains("Sauna"), text)
    }

    /// Found on the owner's data: right after a journal break every answer of the day was named.
    func testWithoutEnoughJournalDaysTheJournalSaysNothing() throws {
        var journal = (0..<10).map { JournalEntry(day: key(50 + $0), question: "Single", answeredYes: true, notes: nil) }
        journal.append(JournalEntry(day: key(60), question: "Single", answeredYes: true, notes: nil))
        journal.append(JournalEntry(day: key(60), question: "Alcohol", answeredYes: true, notes: nil))
        let text = try XCTUnwrap(picture(history() + [usualRow(60)], journal: journal))
        XCTAssertFalse(text.contains("Journal"), text)
    }

    func testAtMostFiveAnswersTheRarestFirst() {
        var usual: [JournalEntry] = []
        for day in 0..<20 {
            for (index, name) in ["A", "B", "C", "D", "E", "F", "G"].enumerated() {
                usual.append(JournalEntry(day: key(day), question: name, answeredYes: day < index + 1, notes: nil))
            }
        }
        XCTAssertEqual(DayPicture.notableAnswers(["G", "F", "E", "D", "C", "B", "A", "A"], usual: usual),
                       ["A", "B", "C", "D", "E"])
    }

    func testOnlyAFarOffSkinTemperatureIsUnusual() throws {
        let slight = try XCTUnwrap(picture(history() + [usualRow(60, skin: 0.1)]))
        XCTAssertFalse(slight.contains("skin temperature"), slight)
        let far = try XCTUnwrap(picture(history() + [usualRow(60, skin: 0.9)]))
        XCTAssertTrue(far.contains("Unusual: skin temperature up."), far)
    }

    func testADayWithNothingHasNoPicture() {
        XCTAssertNil(picture(history(), day: 61))
        XCTAssertTrue(DayPicture.pictures(rows: [], workouts: [], journal: [], from: key(0), to: key(30),
                                          calendar: calendar).isEmpty)
    }

    func testOnlyAJournalOrAWorkoutStillMakesAPicture() throws {
        let workout = WorkoutRow(startTs: ts(61, hour: 9), endTs: ts(61, hour: 10), sport: "Cycling",
                                 source: "manual", durationS: 3_600, energyKcal: nil, avgHr: nil, maxHr: nil,
                                 strain: nil, distanceM: nil, zonesJSON: nil, notes: nil, steps: nil)
        let text = try XCTUnwrap(picture(history(), day: 61, workouts: [workout]))
        XCTAssertEqual(text, "\(key(61)) (Sunday). Training: Cycling in the morning.")
    }

    func testEveryDayOfTheRangeIsWalkedOnceInOrder() {
        let rows = history(90)
        let pictures = DayPicture.pictures(rows: rows, workouts: [], journal: [], from: key(60), to: key(89),
                                           calendar: calendar)
        XCTAssertEqual(pictures.map(\.day), (60..<90).map(key))
    }

    func testTheRangeCrossesTheChangeOfClocks() {
        // 2026-10-25 is the end of summer time in Berlin.
        let rows = (0..<120).map { usualRow($0) }
        let pictures = DayPicture.pictures(rows: rows, workouts: [], journal: [], from: "2026-10-23",
                                           to: "2026-10-27", calendar: calendar)
        XCTAssertEqual(pictures.map(\.day), ["2026-10-23", "2026-10-24", "2026-10-25", "2026-10-26", "2026-10-27"])
    }

    func testBandsNeedEnoughUsualValues() {
        XCTAssertNil(DayPicture.band(10, Array(repeating: 5, count: DayPicture.minimumUsual - 1)))
        XCTAssertEqual(DayPicture.band(5, (0..<20).map { Double($0 % 3) + 4 }), .usual)
        XCTAssertEqual(DayPicture.band(nil, (0..<20).map(Double.init)), nil)
        XCTAssertEqual(DayPicture.band(100, (0..<20).map(Double.init)), .high)
        XCTAssertEqual(DayPicture.band(-100, (0..<20).map(Double.init)), .low)
    }
}
