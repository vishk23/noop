import XCTest
@testable import NoopCore

/// #97: a data question failed with HTTP 400 "text content blocks must be non-empty". A streamed round can hold
/// a text block that never got a delta (an empty text before the tool call), or a block of another kind the
/// stream turned into empty text; echoing that assistant turn back in the next round is what the API refuses.
/// The echo keeps tool calls and real text, and only those. iOS, macOS and Android share this file.
final class AnthropicEchoTests: XCTestCase {
    func testEmptyAndBlankTextBlocksAreNotEchoed() {
        let content: [[String: Any]] = [
            ["type": "text", "text": ""],
            ["type": "text", "text": "  \n"],
            ["type": "tool_use", "id": "t1", "name": "sleep", "input": [String: Any]()],
        ]
        let echo = AnthropicClient.assistantEcho(content)
        XCTAssertEqual(echo.count, 1)
        XCTAssertEqual(echo.first?["type"] as? String, "tool_use")
    }

    func testRealTextAndToolCallsAreKeptInOrder() {
        let content: [[String: Any]] = [
            ["type": "text", "text": "Let me look."],
            ["type": "tool_use", "id": "t1", "name": "sleep", "input": [String: Any]()],
            ["type": "tool_use", "id": "t2", "name": "hrv", "input": [String: Any]()],
        ]
        let echo = AnthropicClient.assistantEcho(content)
        XCTAssertEqual(echo.compactMap { $0["type"] as? String }, ["text", "tool_use", "tool_use"])
        XCTAssertEqual(echo.first?["text"] as? String, "Let me look.")
    }
}
