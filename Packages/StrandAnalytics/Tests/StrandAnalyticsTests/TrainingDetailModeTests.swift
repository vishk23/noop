import XCTest
@testable import StrandAnalytics

/// Simple or Detailed, and "How was yesterday?" (§9.3, Q72).
final class TrainingDetailModeTests: XCTestCase {
    func testTheChoiceWinsElseNewAndWalkersStartSimple() {
        XCTAssertEqual(TrainingDetailMode.resolve(stored: "simple", hasTrainingHistory: true, walksByPlan: false), .simple)
        XCTAssertEqual(TrainingDetailMode.resolve(stored: nil, hasTrainingHistory: true, walksByPlan: false), .detailed,
                       "an existing wearer keeps what they had")
        XCTAssertEqual(TrainingDetailMode.resolve(stored: nil, hasTrainingHistory: false, walksByPlan: false), .simple)
        XCTAssertEqual(TrainingDetailMode.resolve(stored: nil, hasTrainingHistory: true, walksByPlan: true), .detailed,
                       "starting a walking plan never switches someone who already trains")
        XCTAssertEqual(TrainingDetailMode.resolve(stored: nil, hasTrainingHistory: false, walksByPlan: true), .simple)
    }

    func testDetailedIsOfferedOnceAfterFourWeeks() {
        XCTAssertTrue(TrainingDetailMode.shouldOffer(mode: .simple, offered: nil, firstTrainingDay: "2026-11-01",
                                                     today: "2026-11-29"))
        XCTAssertFalse(TrainingDetailMode.shouldOffer(mode: .simple, offered: nil, firstTrainingDay: "2026-11-10",
                                                      today: "2026-11-29"))
        XCTAssertFalse(TrainingDetailMode.shouldOffer(mode: .simple, offered: "2026-11-29", firstTrainingDay: "2026-10-01",
                                                      today: "2026-12-29"), "once")
        XCTAssertFalse(TrainingDetailMode.shouldOffer(mode: .detailed, offered: nil, firstTrainingDay: "2026-10-01",
                                                      today: "2026-11-29"))
    }

    func testSorenessIsKeptByDayAndClosesTheQuestion() {
        let name = "yesterday-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        XCTAssertTrue(YesterdayCheck.isOpen(today: "2026-12-01", hasSessionToAsk: true, defaults: d))
        YesterdayCheck.record(.some, day: "2026-12-01", defaults: d)
        XCTAssertEqual(YesterdayCheck.soreness(d)["2026-12-01"], .some)
        XCTAssertFalse(YesterdayCheck.isOpen(today: "2026-12-01", hasSessionToAsk: true, defaults: d))
        XCTAssertFalse(YesterdayCheck.isOpen(today: "2026-12-02", hasSessionToAsk: false, defaults: d))
        XCTAssertEqual(YesterdayCheck.Effort.hard.rpe, 8)
    }
}
