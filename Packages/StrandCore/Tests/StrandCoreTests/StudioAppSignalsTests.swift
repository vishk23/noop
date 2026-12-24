import XCTest
@testable import StrandCore
import WhoopStore

/// Signals from the rest of the app for the morning offer (round 2 C.P6).
final class StudioAppSignalsTests: XCTestCase {
    func testRecentJournalCycleAndSleepSignals() {
        let journal = [
            JournalEntry(day: "2026-03-09", question: "Drank alcohol", answeredYes: true, notes: nil),
            JournalEntry(day: "2026-03-01", question: "Felt stressed", answeredYes: true, notes: nil),
            JournalEntry(day: "2026-03-10", question: "High stress", answeredYes: false, notes: nil),
        ]
        XCTAssertEqual(StudioAppSignals.signals(journal: journal, cycleSymptomsToday: ["tired", "acne"], sleepDebt: true,
                                                today: "2026-03-10"),
                       [.journalAlcohol, .cycleSymptoms, .sleepDebt])
        XCTAssertEqual(StudioAppSignals.signals(journal: [], cycleSymptomsToday: ["acne"], sleepDebt: false,
                                                today: "2026-03-10"), [])
    }

    /// Last night's alcohol reaches one morning only (S47).
    func testAJournalDayReachesOneMorning() {
        let journal = [JournalEntry(day: "2026-03-09", question: "Drank alcohol", answeredYes: true, notes: nil)]
        XCTAssertEqual(StudioAppSignals.signals(journal: journal, cycleSymptomsToday: [], sleepDebt: false,
                                                today: "2026-03-10"), [.journalAlcohol])
        XCTAssertEqual(StudioAppSignals.signals(journal: journal, cycleSymptomsToday: [], sleepDebt: false,
                                                today: "2026-03-11"), [])
        XCTAssertEqual(StudioAppSignals.signals(journal: journal, cycleSymptomsToday: [], sleepDebt: false,
                                                today: "2026-03-09"), [])
    }
}
