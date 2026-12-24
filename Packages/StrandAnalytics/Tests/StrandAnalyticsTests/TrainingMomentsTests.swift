import XCTest
@testable import StrandAnalytics

/// Moments worth celebrating, each once, never while the safety layer switches them off (§9.7, §9.2 rule 5).
final class TrainingMomentsTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "moments-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testTheFirstSessionIsTheFirstEverNotTheFirstOfAWindow() {
        let first = TrainingMoments.detect(firstEverDay: "2026-12-01", trainedToday: true, weeks: [],
                                           comeback: .none, today: "2026-12-01")
        XCTAssertEqual(first.map(\.kind), [.firstSession])
        XCTAssertTrue(TrainingMoments.detect(firstEverDay: "2025-03-01", trainedToday: true, weeks: [],
                                             comeback: .none, today: "2026-12-01").isEmpty)
    }

    func testTheFirstEnoughWeekOnlyWhenNoEarlierOneMet() {
        let new = [(start: "2026-11-16", met: false, complete: true), (start: "2026-11-23", met: true, complete: true),
                   (start: "2026-11-30", met: false, complete: false)]
        XCTAssertEqual(TrainingMoments.detect(firstEverDay: nil, trainedToday: false, weeks: new, comeback: .none,
                                              today: "2026-12-01").map(\.kind), [.firstEnoughWeek])
        let habit = [(start: "2026-11-16", met: true, complete: true), (start: "2026-11-23", met: true, complete: true)]
        XCTAssertTrue(TrainingMoments.detect(firstEverDay: nil, trainedToday: false, weeks: habit, comeback: .none,
                                             today: "2026-12-01").isEmpty, "an old habit is not new")
    }

    func testTheReturnAndPlanStepsAreMoments() {
        let back = TrainingComeback.Reading(away: false, daysSinceTraining: 0, returnedOn: "2026-12-01",
                                            lightUntil: "2026-12-07")
        XCTAssertEqual(TrainingMoments.detect(firstEverDay: "2025-01-01", trainedToday: true, weeks: [], comeback: back,
                                              today: "2026-12-01").map(\.kind), [.comeback])
        XCTAssertEqual(TrainingMoments.stepMoment(kind: "walk", step: 3, of: 15, today: "2026-12-01")?.step, 4)
        XCTAssertEqual(TrainingMoments.stepMoment(kind: "run", step: 13, of: 14, today: "2026-12-01")?.kind, .runPlanDone)
        XCTAssertNil(TrainingMoments.stepMoment(kind: "walk", step: 0, of: 15, today: "2026-12-01"))
    }

    func testEachMomentOnceAndNoneWhileSuppressed() {
        let d = defaults()
        let m = TrainingMoments.Moment(key: "firstSession", kind: .firstSession, day: "2026-12-01")
        XCTAssertTrue(TrainingMoments.record([m], suppressed: true, defaults: d).isEmpty)
        XCTAssertTrue(TrainingMoments.ledger(d).isEmpty, "nothing recorded, so nothing celebrated later")
        XCTAssertEqual(TrainingMoments.record([m], suppressed: false, defaults: d).count, 1)
        let again = TrainingMoments.Moment(key: "firstSession", kind: .firstSession, day: "2026-12-02")
        XCTAssertTrue(TrainingMoments.record([again], suppressed: false, defaults: d).isEmpty)
        XCTAssertEqual(TrainingMoments.today("2026-12-01", defaults: d).map(\.key), ["firstSession"])
        XCTAssertTrue(TrainingMoments.today("2026-12-02", defaults: d).isEmpty)
    }
}
