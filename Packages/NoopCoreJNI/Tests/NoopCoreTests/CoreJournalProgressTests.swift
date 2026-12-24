import XCTest
@testable import NoopCore

/// `math.journalProgress`: Android's journal head reads the run of answered days and the fill from the
/// day before from the same core helper iOS uses.
final class CoreJournalProgressTests: XCTestCase {
    func testStreakAndFillCrossTheBridge() async throws {
        let args = #"""
        {"tracked":["Alcohol","Caffeine","Water"],"today":"2026-12-06",
         "answeredDays":["2026-12-05","2026-12-04","2026-12-02"],
         "dayAnswers":{"Alcohol":true},"dayNumbers":{},
         "previousAnswers":{"Alcohol":false,"Caffeine":true},"previousNumbers":{"Water":2.5}}
        """#
        let json = await CoreCall.run("math.journalProgress", args)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["streak"] as? Int, 2)
        XCTAssertEqual(object["fillAnswers"] as? [String: Bool], ["Caffeine": true])
        XCTAssertEqual(object["fillNumbers"] as? [String: Double], ["Water": 2.5])
    }
}
