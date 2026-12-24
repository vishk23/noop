import XCTest
import WhoopStore
@testable import NoopCore

/// Saved ECGs on Android (parity plan 2.3): a reading lists with its words, its strip keeps a lost second as a
/// gap, and deleting removes it.
final class CoreEcgTests: XCTestCase {
    func testAReadingListsReadsBackWithItsGapAndDeletes() async throws {
        let store = try await WhoopStore.inMemory()
        let row = EcgReadingRow(id: "r1", deviceId: "mg", wrist: "left", startTs: 1_761_650_000, endTs: 1_761_650_030,
                                strapTerminalTs: nil, resultCode: 1, category: "sinusRhythm", averageHr: 62,
                                variabilityRaw: 48, quality: 3, unreadableMask: 0, interruptions: 0, sampleCount: 300,
                                missingSegments: 1, status: "complete")
        let second = Array(repeating: Int16(0), count: CoreEcg.sampleRate)
        try await store.saveEcgReading(row, packets: [
            .init(sequence: 0, strapSeconds: nil, strapSubseconds: nil, isPlaceholder: false, samples: second),
            .init(sequence: 1, strapSeconds: nil, strapSubseconds: nil, isPlaceholder: true, samples: []),
            .init(sequence: 2, strapSeconds: nil, strapSubseconds: nil, isPlaceholder: false, samples: second)])

        let list = await CoreEcg.run("ecg.readings", args: [:], store: store)
        XCTAssertTrue(list.contains(#""title":"Sinus rhythm""#))
        XCTAssertTrue(list.contains(#""tone":"positive""#))
        let detail = await CoreEcg.run("ecg.reading", args: ["id": "r1"], store: store)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(detail.utf8)) as? [String: Any])
        let samples = try XCTUnwrap(json["trace"] as? [Any])
        XCTAssertEqual(samples.count, 3 * CoreEcg.sampleRate)
        XCTAssertTrue(samples[CoreEcg.sampleRate] is NSNull)
        XCTAssertNil(json["analysis"] as? [String: Any], "a flat strip has no beats to measure")

        let after = await CoreEcg.run("ecg.delete", args: ["id": "r1"], store: store)
        XCTAssertEqual(after, #"{"readings":[]}"#)
    }

    /// Today's timeline asks only for the readings that ended in its days; the Saved ECGs page still lists all.
    func testReadingsWithALowerBoundListOnlyTheRecentOnes() async throws {
        let store = try await WhoopStore.inMemory()
        for (id, start) in [("old", 1_761_000_000), ("new", 1_761_650_000)] {
            let row = EcgReadingRow(id: id, deviceId: "mg", wrist: "left", startTs: start, endTs: start + 30,
                                    strapTerminalTs: nil, resultCode: 1, category: "sinusRhythm", averageHr: 62,
                                    variabilityRaw: nil, quality: 3, unreadableMask: 0, interruptions: 0,
                                    sampleCount: 0, missingSegments: 0, status: "complete")
            try await store.saveEcgReading(row, packets: [])
        }
        func ids(_ json: String) throws -> [String] {
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            return try XCTUnwrap(object["readings"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        }
        let all = await CoreEcg.run("ecg.readings", args: [:], store: store)
        XCTAssertEqual(try ids(all), ["new", "old"])
        let recent = await CoreEcg.run("ecg.readings", args: ["endingFrom": 1_761_650_030], store: store)
        XCTAssertEqual(try ids(recent), ["new"])
    }
}
