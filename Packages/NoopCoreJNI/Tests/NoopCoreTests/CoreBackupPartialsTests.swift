import XCTest
import NoopCore

/// Android's folder backup writes under the core's partial suffix and removes what a stopped run left, by the rule
/// the iPhone uses (`BackupArchive.isLeftoverPartial`).
final class CoreBackupPartialsTests: XCTestCase {
    func testTheCoreNamesTheSuffixAndTheLeftovers() async throws {
        let args = #"{"names":["noop-backup-20261124-042531.noopbak.partial","noop-backup-20261209-163157.noopbak","notes.partial"]}"#
        let json = await CoreCall.run("backup.partials", args)
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(answer["suffix"] as? String, ".partial")
        XCTAssertEqual(answer["leftovers"] as? [String], ["noop-backup-20261124-042531.noopbak.partial"])
    }
}
