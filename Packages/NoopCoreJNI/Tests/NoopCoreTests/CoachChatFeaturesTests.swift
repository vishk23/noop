import Foundation
import XCTest
@testable import NoopCore

/// The chat overhaul's engine pieces (COACH_CHAT_PLAN.md, part B) that need no provider and no store:
/// reply versions, ratings, kept chats, the daily limit, the transcription wire and the stored formats.
final class CoachChatFeaturesTests: XCTestCase {

    // MARK: Versions and ratings

    func testVersionsSwitchTheShownTextAndKeepEveryVersion() {
        let reply = ChatMessage(role: .assistant, text: "second")
        let both = reply.withVersions(["first", "second"], showing: 1)
        XCTAssertEqual(both.shownVersionIndex, 1)
        let back = both.withVersions(both.versions, showing: 0)
        XCTAssertEqual(back.text, "first")
        XCTAssertEqual(back.versions, ["first", "second"])
        XCTAssertEqual(back.shownVersionIndex, 0)
        XCTAssertEqual(back.id, reply.id, "a version switch is the same message")
    }

    func testOneVersionShowsNoCounter() {
        XCTAssertNil(ChatMessage(role: .assistant, text: "only").shownVersionIndex)
    }

    func testOutOfRangeVersionChangesNothing() {
        let reply = ChatMessage(role: .assistant, text: "a").withVersions(["a", "b"], showing: 0)
        XCTAssertEqual(reply.withVersions(reply.versions, showing: 5).text, "a")
    }

    func testRatingIsCarriedThroughEveryCopy() {
        let rated = ChatMessage(role: .assistant, text: "x").rated(-1)
        XCTAssertEqual(rated.rating, -1)
        XCTAssertEqual(rated.replacingText("y").rating, -1)
        XCTAssertEqual(rated.attaching(toolsUsed: ["get_readiness"], memoryWrites: []).rating, -1)
        XCTAssertNil(rated.rated(nil).rating)
    }

    func testAttachmentsSurviveATextReplacement() {
        let voice = ChatMessage(role: .user, text: "heard", voiceFile: "a.wav", voiceOnDevice: true)
        let replaced = voice.replacingText("heard better")
        XCTAssertEqual(replaced.voiceFile, "a.wav")
        XCTAssertTrue(replaced.voiceOnDevice)
    }

    // MARK: Stored formats

    func testOldMessagesStillLoad() throws {
        let json = #"{"id":"6B1B2C3D-0000-4000-8000-000000000001","role":"assistant","text":"hi"}"#
        let message = try JSONDecoder().decode(ChatMessage.self, from: Data(json.utf8))
        XCTAssertNil(message.rating)
        XCTAssertEqual(message.versions, [])
        XCTAssertNil(message.photoFile)
        XCTAssertFalse(message.voiceOnDevice)
    }

    func testNewFieldsRoundTrip() throws {
        let message = ChatMessage(role: .user, text: "q", rating: 1, versions: ["a", "b"], photoFile: "p.jpg",
                                  voiceFile: "v.wav", voiceOnDevice: true)
        let back = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(back, message)
    }

    func testOldConversationsStillLoadAndNewFieldsRoundTrip() throws {
        let old = #"{"id":"6B1B2C3D-0000-4000-8000-000000000002","title":"t","createdAt":0,"updatedAt":0,"messages":[]}"#
        let loaded = try JSONDecoder().decode(CoachConversation.self, from: Data(old.utf8))
        XCTAssertFalse(loaded.isPrivate)
        XCTAssertNil(loaded.topic)
        XCTAssertNil(loaded.verbosity)

        let source = UUID()
        let convo = CoachConversation(title: "x", topic: .sleep, verbosity: .concise, branchedFrom: source)
        let back = try JSONDecoder().decode(CoachConversation.self, from: JSONEncoder().encode(convo))
        XCTAssertEqual(back.topic, .sleep)
        XCTAssertEqual(back.verbosity, .concise)
        XCTAssertEqual(back.branchedFrom, source)
    }

    func testAnUnknownTopicLoadsAsNone() throws {
        let json = #"{"id":"6B1B2C3D-0000-4000-8000-000000000003","title":"t","createdAt":0,"updatedAt":0,"messages":[],"topic":"astrology"}"#
        XCTAssertNil(try JSONDecoder().decode(CoachConversation.self, from: Data(json.utf8)).topic)
    }

    // MARK: Keeping chats

    func testOldChatsGoUnlessPinned() {
        let now = Date(timeIntervalSince1970: 100 * 86_400)
        let fresh = CoachConversation(title: "fresh", updatedAt: now.addingTimeInterval(-5 * 86_400))
        let old = CoachConversation(title: "old", updatedAt: now.addingTimeInterval(-40 * 86_400))
        let pinned = CoachConversation(title: "pinned", updatedAt: now.addingTimeInterval(-400 * 86_400), pinned: true)
        let kept = CoachConversationStore.retained([fresh, old, pinned], keepDays: 30, now: now)
        XCTAssertEqual(kept.map(\.title), ["fresh", "pinned"])
        XCTAssertEqual(CoachConversationStore.retained([fresh, old, pinned], keepDays: 0, now: now).count, 3)
    }

    // MARK: Daily limit

    func testDailyLimit() {
        XCTAssertNil(CoachChatPrefs.dailyLimitMessage(asked: 500, limit: 0), "0 means no limit")
        XCTAssertNil(CoachChatPrefs.dailyLimitMessage(asked: 9, limit: 10))
        XCTAssertNotNil(CoachChatPrefs.dailyLimitMessage(asked: 10, limit: 10))
    }

    // MARK: Topic

    func testEveryTopicNamesItsArea() {
        for topic in CoachChatTopic.allCases {
            XCTAssertTrue(topic.promptClause.contains(topic.rawValue), topic.rawValue)
        }
    }

    // MARK: Transcription wire

    func testGeminiTextJoinsTheFirstCandidatesParts() {
        let json: [String: Any] = ["candidates": [["content": ["parts": [["text": "Wie war "], ["text": "mein Schlaf?"]]]]]]
        XCTAssertEqual(AICoachEngine.geminiText(json), "Wie war mein Schlaf?")
        XCTAssertEqual(AICoachEngine.geminiText([:]), "")
    }

    func testMultipartBodyCarriesFieldsAndFile() {
        let body = AICoachEngine.multipartBody(boundary: "B", fields: ["model": "m"], fileField: "file",
                                               fileName: "v.wav", mimeType: "audio/wav", file: Data("RIFF".utf8))
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("--B\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nm\r\n"))
        XCTAssertTrue(text.contains("name=\"file\"; filename=\"v.wav\"\r\nContent-Type: audio/wav\r\n\r\nRIFF\r\n"))
        XCTAssertTrue(text.hasSuffix("--B--\r\n"))
    }
}
