import Foundation
import XCTest
import StrandCore
import StrandTraining
@testable import NoopCore

/// The load calendar's drawing both apps take from the core (`LoadCalendarLayout`, design critique 2026-11-30).
final class LoadCalendarLayoutTests: XCTestCase {
    private let week: [TrainingWeekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]

    private func lane(_ loads: [Double?], _ low: Double? = nil, _ high: Double? = nil) -> LoadCalendarLayout.Lane {
        .init(loads: loads, usualLow: low, usualHigh: high)
    }

    func testEachLaneIsDrawnAgainstItsOwnUsualDaySoOneLineServesBoth() {
        // Strength 100 a usual day, cardio 400: a day at each lane's usual reaches the same height, the line.
        let layout = LoadCalendarLayout(weekdays: week, allFuture: false,
                                        strength: lane([100, nil, nil, nil, nil, nil, nil], 50, 100),
                                        cardio: lane([nil, 400, nil, nil, nil, nil, nil], 200, 400))
        let line = try! XCTUnwrap(layout.usualLine)
        XCTAssertEqual(line, 1 / LoadCalendarLayout.headroom, accuracy: 1e-9)
        XCTAssertEqual(layout.days[0].strength!, line, accuracy: 1e-9)
        XCTAssertEqual(layout.days[1].cardio!, line, accuracy: 1e-9)
        XCTAssertNil(layout.days[0].cardio)
        XCTAssertNil(layout.empty)
    }

    func testADayFarOverTheUsualStillFitsAndLowersTheLine() {
        let layout = LoadCalendarLayout(weekdays: week, allFuture: false,
                                        strength: lane([300, nil, nil, nil, nil, nil, nil], 50, 100),
                                        cardio: lane(Array(repeating: nil, count: 7)))
        XCTAssertEqual(layout.days[0].strength!, 1, accuracy: 1e-9)
        XCTAssertEqual(layout.usualLine!, 1.0 / 3, accuracy: 1e-9)
    }

    func testAWeekWithNothingLoggedIsASentenceNotEmptyBars() {
        let nothing = lane(Array(repeating: nil, count: 7), 50, 100)
        let past = LoadCalendarLayout(weekdays: week, allFuture: false, strength: nothing, cardio: nothing)
        XCTAssertEqual(past.empty, TrainingFlagshipText.emptyWeek)
        let next = LoadCalendarLayout(weekdays: week, allFuture: true, strength: nothing, cardio: nothing)
        XCTAssertEqual(next.empty, TrainingFlagshipText.emptyNextWeek)
    }

    func testWhileLearningThereIsNoUsualLineAndTheBiggestDayFillsTheChart() {
        let layout = LoadCalendarLayout(weekdays: week, allFuture: false,
                                        strength: lane([20, 40, nil, nil, nil, nil, nil]),
                                        cardio: lane(Array(repeating: nil, count: 7)))
        XCTAssertNil(layout.usualLine)
        XCTAssertEqual(layout.days[1].strength!, 1, accuracy: 1e-9)
        XCTAssertEqual(layout.days[0].strength!, 0.5, accuracy: 1e-9)
    }

    func testTheSpokenDaySaysHowEachLaneComparesWithTheUsual() {
        XCTAssertEqual(TrainingFlagshipText.loadWord(nil, low: 50, high: 100), TrainingFlagshipText.loadWord(0, low: 50, high: 100))
        XCTAssertNotEqual(TrainingFlagshipText.loadWord(120, low: 50, high: 100),
                          TrainingFlagshipText.loadWord(80, low: 50, high: 100))
        XCTAssertNotEqual(TrainingFlagshipText.loadWord(30, low: 50, high: 100),
                          TrainingFlagshipText.loadWord(80, low: 50, high: 100))
    }
}
