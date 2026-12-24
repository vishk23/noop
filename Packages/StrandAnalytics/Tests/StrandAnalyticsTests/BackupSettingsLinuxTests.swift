import XCTest
import WhoopStore

/// Exercises the Corelibs Foundation NSNumber distinction used by BackupSettings on Linux.
final class BackupSettingsLinuxTests: XCTestCase {
    func testBooleanAndNumericJSONValuesKeepDistinctContracts() throws {
        let payload = Data(#"{"profile.age":true,"profile.hrMax":1,"profile.weightKg":false,"profile.heightCm":1}"#.utf8)

        let decoded = BackupSettings.decode(payload)

        XCTAssertNil(decoded["profile.age"], "A JSON boolean must not be accepted as numeric 1")
        XCTAssertNil(decoded["profile.weightKg"], "A JSON boolean must not be accepted as numeric 0")
        XCTAssertEqual(decoded["profile.hrMax"] as? Int, 1)
        XCTAssertEqual(decoded["profile.heightCm"] as? Double, 1.0)

        let roundTrip = try XCTUnwrap(BackupSettings.encode(decoded))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: roundTrip) as? [String: Any])
        XCTAssertEqual((json["profile.hrMax"] as? NSNumber)?.intValue, 1)
        XCTAssertEqual((json["profile.heightCm"] as? NSNumber)?.doubleValue, 1.0)
        XCTAssertNil(json["profile.age"])
        XCTAssertNil(json["profile.weightKg"])
    }

    /// The activity-detection switch is the one boolean kind. Android's export passes its settings through this
    /// decode and encode in the core, so a JSON `true` must come out as `true` under Corelibs too, and a number
    /// must not pass as a switch.
    func testActivityDetectionSwitchKeepsItsBooleanThroughTheCore() throws {
        let payload = Data(#"{"activity.detect":true,"activity.walks":false,"activity.level":"more"}"#.utf8)
        let decoded = BackupSettings.decode(payload)
        XCTAssertEqual(decoded["activity.detect"] as? Bool, true)
        XCTAssertEqual(decoded["activity.walks"] as? Bool, false)

        let roundTrip = try XCTUnwrap(BackupSettings.encode(decoded))
        let text = try XCTUnwrap(String(data: roundTrip, encoding: .utf8))
        XCTAssertTrue(text.contains(#""activity.detect":true"#), text)
        XCTAssertTrue(text.contains(#""activity.walks":false"#), text)
        XCTAssertTrue(text.contains(#""activity.level":"more""#), text)

        XCTAssertNil(BackupSettings.decode(Data(#"{"activity.detect":1}"#.utf8))["activity.detect"])
    }
}
