import Foundation
import XCTest
@testable import NoopCore
import StrandAnalytics
import StrandCore
import WhoopStore

/// The words of "Nights like this one" (`SimilarNightsText`, shared by both phones), the Android op that serves them
/// and the "like on Tuesday" field on the activity wire.
final class SimilarNightsCoreTests: XCTestCase {
    private func finding(nights: Int = 10, charge: (Double, Int)? = (58.6, 10), journalNights: Int = 6,
                         evening: [SimilarDays.Outcome] = []) -> SimilarDaysRead.Finding {
        SimilarDaysRead.Finding(
            day: "2026-12-10",
            nights: (0..<nights).map { SimilarDaysRead.Night(day: "2026-11-\(10 + $0)", distance: 0.5, charge: 60, eveningBefore: []) },
            chargeAfter: charge.map { (mean: $0.0, count: $0.1) }, eveningBefore: evening, journalNights: journalNights)
    }

    func testTheSummaryNamesTheNightsAndTheRoundedCharge() {
        let w = try! XCTUnwrap(SimilarNightsText.words(finding(), name: { $0 }))
        XCTAssertTrue(w.summary.contains("10"))
        XCTAssertTrue(w.summary.contains("59"), "58.6 reads as 59: \(w.summary)")
        XCTAssertFalse(w.title.isEmpty)
        XCTAssertFalse(w.footnote.isEmpty)
        XCTAssertNil(w.evening)
    }

    func testWithoutAChargeOrAnEveningThereIsNoCardAndAnEveningAloneLeads() throws {
        // "Ten nights looked alike" alone says nothing (owner, 2026-12-12).
        XCTAssertNil(SimilarNightsText.words(finding(charge: nil), name: { $0 }))
        let w = try XCTUnwrap(SimilarNightsText.words(finding(charge: nil, evening: [.init(label: "alcohol", count: 4)]),
                                                      name: { $0 }))
        XCTAssertTrue(w.summary.contains("alcohol (4 of 10)"), w.summary)
        XCTAssertNil(w.evening, "said once, as the summary")
    }

    func testTheEveningLineNamesAtMostTwoItemsCountedOutOfTheNights() throws {
        let evening = [SimilarDays.Outcome(label: "alcohol", count: 6), .init(label: "late-meal", count: 4),
                       .init(label: "screens", count: 3)]
        let names = ["alcohol": "Alcohol", "late-meal": "Late meal", "screens": "Screens"]
        let w = try XCTUnwrap(SimilarNightsText.words(finding(evening: evening), name: { names[$0] ?? $0 }))
        let line = try XCTUnwrap(w.evening)
        XCTAssertTrue(line.contains("Alcohol (6 of 10)"), line)
        XCTAssertTrue(line.contains("Late meal (4 of 10)"), line)
        XCTAssertFalse(line.contains("Screens"), "two at most")
        XCTAssertFalse(line.contains("alcohol"), "named, never the stored key")
    }

    func testNoEveningLineFromTooFewJournalNightsOrSingleOccurrences() {
        let evening = [SimilarDays.Outcome(label: "alcohol", count: 2)]
        XCTAssertNil(SimilarNightsText.words(finding(journalNights: 2, evening: evening), name: { $0 })?.evening)
        XCTAssertNil(SimilarNightsText.words(finding(evening: [.init(label: "alcohol", count: 1)]), name: { $0 })?.evening)
        XCTAssertNotNil(SimilarNightsText.words(finding(journalNights: 3, evening: evening), name: { $0 })?.evening)
    }

    func testTheWordsHaveNoDashes() {
        let w = try! XCTUnwrap(SimilarNightsText.words(finding(evening: [.init(label: "a", count: 5)]), name: { $0 }))
        for text in [w.title, w.summary, w.evening ?? "", w.footnote] {
            XCTAssertFalse(text.contains("–") || text.contains("—"), text)
        }
    }

    func testTheOpAnswersNullWithoutHistoryAndRejectsAMissingDay() async throws {
        let store = try await WhoopStore.inMemory()
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: ["my-whoop"])
        let none = await CoreSimilarDays.run("sleep.similarNights", args: ["day": "2026-12-10"], store: store, reader: reader)
        XCTAssertEqual(none, "null")
        let noDay = await CoreSimilarDays.run("sleep.similarNights", args: [:], store: store, reader: reader)
        XCTAssertNil(noDay)
        let otherOp = await CoreSimilarDays.run("sleep.other", args: ["day": "2026-12-10"], store: store, reader: reader)
        XCTAssertNil(otherOp)
    }

    func testTheOpServesTheCardFromAStoreWithEnoughNights() async throws {
        let store = try await WhoopStore.inMemory()
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        let start = c.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        func day(_ i: Int) -> String { StoreReader.localDayKey(c.date(byAdding: .day, value: i, to: start)!) }
        var rows: [DailyMetric] = []
        for i in 0..<200 {
            let a = Double((i * 37) % 101) / 100, b = Double((i * 53) % 97) / 96
            let sleep = 410 + 70 * a
            rows.append(DailyMetric(day: day(i), totalSleepMin: sleep, efficiency: nil, deepMin: sleep * 0.18,
                                    remMin: sleep * 0.22, lightMin: nil, disturbances: 6, restingHr: 50 + Int(5 * b),
                                    avgHrv: 50 + 20 * b, recovery: 60 + 30 * a, strain: nil, exerciseCount: nil,
                                    skinTempDevC: 0, respRateBpm: 14.5))
        }
        _ = try await store.upsertDailyMetrics(rows, deviceId: MetricResolver.whoopSource + "-noop")
        let reader = StoreReader(store: store, activeDeviceId: "my-whoop", registeredWhoopIds: ["my-whoop"])
        let answer = await CoreSimilarDays.run("sleep.similarNights", args: ["day": day(199), "lang": "en"],
                                               store: store, reader: reader)
        let json = try XCTUnwrap(answer)
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], json)
        XCTAssertEqual(o["day"] as? String, day(199))
        XCTAssertGreaterThanOrEqual(o["count"] as? Int ?? 0, SimilarDays.minimumNeighbors)
        let words = try XCTUnwrap(o["words"] as? [String: Any])
        XCTAssertNotNil(words["title"] as? String)
        XCTAssertNotNil(words["summary"] as? String)
        XCTAssertNotNil(words["footnote"] as? String)
    }

    func testTheActivityWireCarriesLikeBeforeAndTheWordForIt() throws {
        XCTAssertEqual(CoreActivity.words["likeOn"], "Like on %@: %@?")
        let item = CoreActivity.Item(id: "heartRate:1", track: "heartRate", start: 1, end: 61, avgBpm: 120, load: 1,
                                     kinds: ["cycle"], state: "open", asks: true, strapStepsMissing: false, likeBefore: 42)
        let data = try JSONEncoder().encode(item)
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(o["likeBefore"] as? Int, 42)
    }
}
