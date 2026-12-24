import XCTest
@testable import StrandCore
import WhoopStore

/// The day's steps leave out the time of sessions without footfalls (`DailyAnalysis.stepExclusionSpans`).
final class NoFootfallStepSpansTests: XCTestCase {
    private func row(_ sport: String, _ start: Int, _ end: Int) -> WorkoutRow {
        WorkoutRow(startTs: start, endTs: end, sport: sport, source: "health-connect", durationS: Double(end - start),
                   energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil,
                   notes: nil, steps: nil)
    }

    func testSwimsRidesAndRowsAreSessionsWithoutFootfalls() {
        for sport in ["Pool swim", "Open-water swim", "Cycling", "Indoor cycle", "Mountain biking", "Spinning",
                      "Rowing", "Row machine", "Kayaking", " pool SWIM ", "Swimming", "Hand cycling", "Wheelchair run",
                      "Indoor Bike", "Rower", "Paddleboarding"] {
            XCTAssertTrue(WorkoutCatalog.isNoFootfall(sport), sport)
        }
    }

    func testSportsWithStridesKeepTheirSteps() {
        for sport in ["Running", "Walking", "Hiking", "Strength Training", "Tennis", "Skiing", "Ice skating", "Swim Bike Run", "Triathlon"] {
            XCTAssertFalse(WorkoutCatalog.isNoFootfall(sport), sport)
        }
    }

    func testOnlyTheSessionsWithoutFootfallsAreExcluded() {
        let rows = [row("Running", 100, 200), row("Pool swim", 300, 400), row("Indoor cycle", 500, 600),
                    row("Pool swim", 700, 700)]
        XCTAssertEqual(DailyAnalysis.stepExclusionSpans(rows), [300 ..< 400, 500 ..< 600],
                       "a run keeps its steps and a session without length excludes nothing")
    }

    /// Changing a session's sport afterwards re-derives its day: the span stays, what it excludes does not.
    func testASportChangeChangesTheDaysSignature() {
        let spans = [300 ..< 400]
        XCTAssertNotEqual(DailyAnalysis.effortWorkoutSignature(dayStart: 0, spans: spans, dismissed: []),
                          DailyAnalysis.effortWorkoutSignature(dayStart: 0, spans: spans, dismissed: [],
                                                               withoutFootfalls: spans))
    }
}
