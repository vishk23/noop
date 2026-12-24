import Foundation
import XCTest
import SemanticMemory
import WhoopStore
@testable import NoopCore

/// The coach memory as both platforms now run it (2026-12-12): old journal answers folded per question and month, so
/// the queue holds hundreds of rows instead of thousands of single yes/no answers.
@MainActor
final class CoachSemanticMemoryCoreTests: XCTestCase {
    private func entry(_ day: String, _ question: String, _ yes: Bool, note: String? = nil) -> JournalEntry {
        JournalEntry(day: day, question: question, answeredYes: yes, notes: note)
    }

    func testOneSensitivityRuleReadsTheQuestionAndItsNotes() {
        // The days in words and the journal documents ask the same question of an entry (review 2026-12-12): an
        // entry private only by its notes is private for both.
        let byNote = entry("2026-12-01", "Evening routine", true, note: "CBD-Öl vor dem Schlafen")
        XCTAssertTrue(CoachSemanticMemory.isSensitiveJournal(byNote))
        XCTAssertFalse(CoachSemanticMemory.isSensitiveJournal(entry("2026-12-01", "Evening routine", true)))
    }

    func testTheCutoffIsThePreviousCalendarMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T09:00:00Z")!
        XCTAssertEqual(CoachSemanticMemory.groupingCutoffMonth(now: now, calendar: calendar), "2026-11")
        let january = ISO8601DateFormatter().date(from: "2027-01-03T09:00:00Z")!
        XCTAssertEqual(CoachSemanticMemory.groupingCutoffMonth(now: january, calendar: calendar), "2026-12")
    }

    func testOldAnswersFoldIntoOneDocumentPerQuestionAndMonth() {
        var entries: [JournalEntry] = []
        for day in 1...28 {
            entries.append(entry(String(format: "2025-05-%02d", day), "Alcohol", day % 7 == 0))
            entries.append(entry(String(format: "2025-05-%02d", day), "Stretching", day % 2 == 0))
        }
        let documents = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                      proposals: [], allowedScopes: [.personalLogs])
        let answers = documents.filter { $0.sourceKind == .journalQuestion }
        XCTAssertEqual(answers.count, 2, "56 answers, two questions, one month")
        let alcohol = answers.first { $0.text.contains("Alcohol") }!.text
        XCTAssertTrue(alcohol.hasPrefix("2025-05: Alcohol — "))
        XCTAssertTrue(alcohol.contains("(4: 07, 14, 21, 28)"), alcohol)
        XCTAssertTrue(alcohol.contains("(24)"), alcohol)
    }

    func testRecentAnswersStayOneDocumentEach() {
        let today = Date()
        let formatter = CoachSemanticMemory.makeDayFormatter()
        let days = (0..<3).map { formatter.string(from: today.addingTimeInterval(Double(-$0) * 86_400)) }
        let entries = days.map { entry($0, "Alcohol", true) }
        let documents = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                      proposals: [], allowedScopes: [.personalLogs])
        XCTAssertEqual(documents.filter { $0.sourceKind == .journalQuestion }.count, 3)
    }

    func testNotesStayTheirOwnDocumentEvenInAFoldedMonth() {
        let entries = [entry("2025-05-03", "Stress", true, note: "Krach mit dem Chef"),
                       entry("2025-05-04", "Stress", false)]
        let documents = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                      proposals: [], allowedScopes: [.personalLogs])
        XCTAssertEqual(documents.filter { $0.sourceKind == .journalQuestion }.count, 1)
        let notes = documents.filter { $0.sourceKind == .journalNote }
        XCTAssertEqual(notes.count, 1)
        XCTAssertTrue(notes[0].text.contains("Krach mit dem Chef"))
    }

    func testASensitiveAnswerMakesItsWholeMonthSensitive() {
        let entries = [entry("2025-05-03", "Evening routine", true, note: "CBD-Öl vor dem Schlafen"),
                       entry("2025-05-04", "Evening routine", false)]
        let personal = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                     proposals: [], allowedScopes: [.personalLogs])
        XCTAssertTrue(personal.filter { $0.sourceKind == .journalQuestion }.isEmpty,
                      "a month holding a sensitive answer never reaches a personal-only scope")
        let sensitive = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                      proposals: [], allowedScopes: [.personalLogs, .sensitiveLogs])
        XCTAssertEqual(sensitive.filter { $0.sourceKind == .journalQuestion && $0.consentScope == .sensitiveLogs }.count, 1)
    }

    func testAFoldedMonthKeepsItsIdentityAsTheDayPasses() {
        let entries = [entry("2025-05-03", "Alcohol", true)]
        let first = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                  proposals: [], allowedScopes: [.personalLogs])
        let second = CoachSemanticMemory.documents(facts: [], conversations: [], journalEntries: entries,
                                                   proposals: [], allowedScopes: [.personalLogs])
        XCTAssertEqual(first.map(\.documentID), second.map(\.documentID))
        XCTAssertEqual(first.map(\.contentHash), second.map(\.contentHash))
    }
}
