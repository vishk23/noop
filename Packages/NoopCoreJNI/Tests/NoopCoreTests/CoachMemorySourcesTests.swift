import Foundation
import XCTest
import SemanticMemory
import StrandCore
import WhoopStore
@testable import NoopCore

/// What the memory learns beyond the wearer's own words (plan 2026-12-12, package 3): what the coach said and the
/// reply to it, the coach's questions still waiting for an answer, and the days in words.
final class CoachMemorySourcesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func documents(_ conversations: [CoachConversation], scopes: Set<SemanticConsentScope> = [.memory],
                           pictures: [DayPicture.Picture] = []) -> [SemanticDocument] {
        CoachSemanticMemory.documents(facts: [], conversations: conversations, journalEntries: [], proposals: [],
                                      allowedScopes: scopes, dayPictures: pictures)
    }

    private func message(_ role: ChatMessage.Role, _ text: String, hoursAgo: Double) -> ChatMessage {
        ChatMessage(role: role, text: text, date: now.addingTimeInterval(-hoursAgo * 3_600))
    }

    func testACoachStatementKeepsTheReplyThatFollowedIt() throws {
        let advice = message(.assistant, "Try going to bed half an hour earlier this week.", hoursAgo: 30)
        let reply = message(.user, "Okay, I will try that from Monday.", hoursAgo: 29)
        let docs = documents([CoachConversation(messages: [message(.user, "I am tired", hoursAgo: 31), advice, reply])])
        let statement = try XCTUnwrap(docs.first { $0.sourceKind == .coachStatement })
        XCTAssertEqual(statement.sourceID, advice.id.uuidString)
        XCTAssertTrue(statement.text.contains("Try going to bed half an hour earlier this week."), statement.text)
        XCTAssertTrue(statement.text.contains("Reply: Okay, I will try that from Monday."), statement.text)
        XCTAssertEqual(statement.consentScope, .memory)
    }

    func testAStatementWithoutAnAnswerHasNoReplyLine() throws {
        let a = message(.assistant, "Your week looked steady.", hoursAgo: 5)
        let b = message(.assistant, "Here is your evening note.", hoursAgo: 4)
        let docs = documents([CoachConversation(messages: [a, b])]).filter { $0.sourceKind == .coachStatement }
        XCTAssertEqual(docs.count, 2)
        XCTAssertFalse(docs.contains { $0.text.contains("Reply:") })
    }

    func testALongAnswerIsKeptAsItsOpeningEndingOnASentence() throws {
        let long = String(repeating: "This sentence is part of a long answer. ", count: 40)
        let text = try XCTUnwrap(CoachSemanticMemory.coachStatementText(message(.assistant, long, hoursAgo: 1),
                                                                         reply: nil))
        let said = try XCTUnwrap(text.split(separator: " ", maxSplits: 1).last)
        XCTAssertLessThanOrEqual(said.count, CoachSemanticMemory.coachStatementCharacters)
        XCTAssertTrue(said.hasSuffix("answer."), String(said))
        XCTAssertNil(CoachSemanticMemory.coachStatementText(message(.assistant, "   ", hoursAgo: 1), reply: nil))
    }

    func testCoachStatementsRankBelowTheWearersOwnWords() throws {
        let docs = documents([CoachConversation(messages: [message(.user, "My knee hurts", hoursAgo: 3),
                                                           message(.assistant, "Rest the knee today.", hoursAgo: 2)])])
        let own = try XCTUnwrap(docs.first { $0.sourceKind == .userMessage })
        let coach = try XCTUnwrap(docs.first { $0.sourceKind == .coachStatement })
        XCTAssertLessThan(coach.priority, own.priority)
    }

    func testAnUnansweredQuestionIsAnOpenThreadUntilTheWearerAnswers() throws {
        let question = message(.assistant, "Good run today. Did the magnesium help you sleep?", hoursAgo: 20)
        let open = CoachConversation(updatedAt: question.date, messages: [message(.user, "hi", hoursAgo: 21), question])
        let thread = try XCTUnwrap(CoachSemanticMemory.openThreadText(open, now: now))
        XCTAssertTrue(thread.hasSuffix(": Did the magnesium help you sleep?"), thread)

        var answered = open
        answered.messages.append(message(.user, "Yes, a bit.", hoursAgo: 19))
        XCTAssertNil(CoachSemanticMemory.openThreadText(answered, now: now))
    }

    func testAThreadOnlyComesFromAQuestionAndOnlyWhileItIsRecent() {
        let statement = CoachConversation(messages: [message(.assistant, "Sleep well tonight.", hoursAgo: 2)])
        XCTAssertNil(CoachSemanticMemory.openThreadText(statement, now: now))
        let old = CoachConversation(messages: [message(.assistant, "How did it go?",
                                                       hoursAgo: Double(CoachSemanticMemory.openThreadDays + 1) * 24)])
        XCTAssertNil(CoachSemanticMemory.openThreadText(old, now: now))
        let recent = CoachConversation(messages: [message(.assistant, "How did it go?", hoursAgo: 2)])
        XCTAssertNotNil(CoachSemanticMemory.openThreadText(recent, now: now))
    }

    func testTheOpenThreadIsIndexedWithItsOwnIdentity() throws {
        let date = Date()
        let conversation = CoachConversation(updatedAt: date, messages: [ChatMessage(role: .assistant,
                                                                                    text: "Shall we plan the week?",
                                                                                    date: date)])
        let thread = try XCTUnwrap(documents([conversation]).first { $0.sourceKind == .openThread })
        XCTAssertEqual(thread.sourceID, "thread|" + conversation.id.uuidString)
        XCTAssertGreaterThan(thread.priority, 80)
    }

    func testTheLastQuestionIsFoundInEveryScript() {
        XCTAssertEqual(CoachSemanticMemory.lastQuestion(in: "Gut gemacht! Hat das Magnesium geholfen? Schlaf gut."),
                       "Hat das Magnesium geholfen?")
        XCTAssertEqual(CoachSemanticMemory.lastQuestion(in: "¿Te ayudó el magnesio?"), "¿Te ayudó el magnesio?")
        XCTAssertEqual(CoachSemanticMemory.lastQuestion(in: "做得好。镁对你的睡眠有帮助吗？"), "镁对你的睡眠有帮助吗？")
        XCTAssertEqual(CoachSemanticMemory.lastQuestion(in: "First?\nSecond one?"), "Second one?")
        XCTAssertNil(CoachSemanticMemory.lastQuestion(in: "No question here."))
        XCTAssertNil(CoachSemanticMemory.lastQuestion(in: "?"))
    }

    func testNothingFromTheCoachWithoutTheMemoryConsent() {
        let conversation = CoachConversation(messages: [message(.assistant, "How are you?", hoursAgo: 1)])
        let docs = documents([conversation], scopes: [.patterns, .personalLogs])
        XCTAssertFalse(docs.contains { $0.sourceKind == .coachStatement || $0.sourceKind == .openThread })
    }

    func testDayPicturesNeedThePatternsConsent() throws {
        let pictures = [DayPicture.Picture(day: "2026-12-10", text: "2026-12-10 (Thursday). Night: a short night."),
                        DayPicture.Picture(day: "2026-12-11", text: "2026-12-11 (Friday). Charge as usual.")]
        XCTAssertTrue(documents([], scopes: [.memory, .personalLogs], pictures: pictures).isEmpty)
        let docs = documents([], scopes: [.patterns], pictures: pictures).filter { $0.sourceKind == .dayPicture }
        XCTAssertEqual(docs.map(\.sourceID), ["day|2026-12-10", "day|2026-12-11"])
        XCTAssertEqual(docs.first?.text, pictures[0].text)
        XCTAssertEqual(docs.first?.consentScope, .patterns)
    }

    func testEveryNewKindHasALabelForTheMemoryPage() {
        for kind in [SemanticSourceKind.coachStatement, .openThread, .dayPicture] {
            XCTAssertFalse(CoachSemanticMemory.kindLabel(kind).isEmpty)
        }
        XCTAssertNotEqual(CoachSemanticMemory.kindLabel(.coachStatement), CoachSemanticMemory.kindLabel(.userMessage))
    }
}
