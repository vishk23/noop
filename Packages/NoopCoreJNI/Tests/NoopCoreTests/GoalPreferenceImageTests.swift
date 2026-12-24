import Foundation
import XCTest
@testable import NoopCore

/// `GoalPreferenceImage` holds the goal preferences on Android and must read them as Apple's `UserDefaults` does on
/// the iPhone that wrote them, since a backup carries them across.
final class GoalPreferenceImageTests: XCTestCase {
    /// What each typed read returns for one stored value.
    private struct Reads {
        var string: String?
        var bool: Bool
        var integer: Int
        var double: Double
        var data: Data? = nil
        var stringArray: [String]? = nil
    }

    /// Apple's `UserDefaults` coercion, written out, so every platform checks the image against the same answers.
    ///
    /// The image exists because the platform's own `UserDefaults` is not that answer on Android: Android and Linux
    /// run swift-corelibs-foundation, which reads text through `NSString.boolValue`/`integerValue` and so takes
    /// "42", "y", " true " and " 1 " as true and "1.0", " 1 " and "1e2" as 1. Comparing the image with the running
    /// platform's `UserDefaults` therefore failed on Linux by construction, and proved nothing there.
    ///
    /// Rows marked "documented" follow Apple's reference for the typed getters: `bool(forKey:)` turns the strings
    /// "true", "YES" and "1" and the numbers 1 and 1.0 into true, and "false", "NO", "0" and 0 into false;
    /// `integer(forKey:)` turns "1", "2", "3"... into their integer and true into 1; `double(forKey:)` turns "1.0"
    /// into 1.0 and true into 1.0; `string(forKey:)` gives a number's string value; `data(forKey:)` and
    /// `stringArray(forKey:)` are nil for any other kind of value. Rows marked "image" are the image's reading
    /// where the reference names no example: a string counts as true only when it is "true", "yes" or "1" in any
    /// case, as an integer only when the whole string is one, and as a double by `NSString.doubleValue`.
    ///
    /// UNCONFIRMED ON APPLE: this table has not yet been checked against Apple's Foundation. The first macOS run
    /// of this package runs `testAppleDefaultsAgreeWithTheTable` below and confirms or corrects it; until then the
    /// "image" rows are the image's own reading, not a measurement of Apple's.
    private static let table: [(value: Any, reads: Reads)] = [
        (true, Reads(string: "1", bool: true, integer: 1, double: 1)),                    // documented
        (false, Reads(string: "0", bool: false, integer: 0, double: 0)),                  // documented
        (0, Reads(string: "0", bool: false, integer: 0, double: 0)),                      // documented
        (-42, Reads(string: "-42", bool: true, integer: -42, double: -42)),               // image
        (1.75, Reads(string: "1.75", bool: true, integer: 1, double: 1.75)),              // image
        ("true", Reads(string: "true", bool: true, integer: 0, double: 0)),               // documented
        ("YES", Reads(string: "YES", bool: true, integer: 0, double: 0)),                 // documented
        ("1", Reads(string: "1", bool: true, integer: 1, double: 1)),                     // documented
        ("false", Reads(string: "false", bool: false, integer: 0, double: 0)),            // documented
        ("NO", Reads(string: "NO", bool: false, integer: 0, double: 0)),                  // documented
        ("0", Reads(string: "0", bool: false, integer: 0, double: 0)),                    // documented
        ("42", Reads(string: "42", bool: false, integer: 42, double: 42)),                // image (bool)
        (" -17.5 ", Reads(string: " -17.5 ", bool: false, integer: 0, double: -17.5)),    // image
        ("nonsense", Reads(string: "nonsense", bool: false, integer: 0, double: 0)),      // image
        ("TRUE", Reads(string: "TRUE", bool: true, integer: 0, double: 0)),               // image (case)
        ("yes", Reads(string: "yes", bool: true, integer: 0, double: 0)),                 // image (case)
        ("y", Reads(string: "y", bool: false, integer: 0, double: 0)),                    // image
        ("2", Reads(string: "2", bool: false, integer: 2, double: 2)),                    // documented, image (bool)
        ("-1", Reads(string: "-1", bool: false, integer: -1, double: -1)),                // image
        ("01", Reads(string: "01", bool: false, integer: 1, double: 1)),                  // image
        ("1.0", Reads(string: "1.0", bool: false, integer: 0, double: 1)),                // documented (double), image
        (" true ", Reads(string: " true ", bool: false, integer: 0, double: 0)),          // image
        (" 1 ", Reads(string: " 1 ", bool: false, integer: 0, double: 1)),               // image
        ("1e2", Reads(string: "1e2", bool: false, integer: 0, double: 100)),              // image
        ("nan", Reads(string: "nan", bool: false, integer: 0, double: 0)),                // image
        (Data([0, 255]), Reads(string: nil, bool: false, integer: 0, double: 0, data: Data([0, 255]))), // documented
        (["one", "two"], Reads(string: nil, bool: false, integer: 0, double: 0, stringArray: ["one", "two"])), // documented
        ([1, 2], Reads(string: nil, bool: false, integer: 0, double: 0)),                 // documented
    ]

    private func assertReads(_ storage: any GoalPreferenceStorage, _ label: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        for (index, row) in Self.table.enumerated() {
            let key = "case\(index)"
            storage.set(row.value, forKey: key)
            let at = "\(label) \(key) \(row.value)"
            XCTAssertEqual(storage.string(forKey: key), row.reads.string, at, file: file, line: line)
            XCTAssertEqual(storage.bool(forKey: key), row.reads.bool, at, file: file, line: line)
            XCTAssertEqual(storage.integer(forKey: key), row.reads.integer, at, file: file, line: line)
            XCTAssertEqual(storage.double(forKey: key), row.reads.double, at, file: file, line: line)
            XCTAssertEqual(storage.data(forKey: key), row.reads.data, at, file: file, line: line)
            XCTAssertEqual(storage.stringArray(forKey: key), row.reads.stringArray, at, file: file, line: line)
        }
        XCTAssertEqual(storage.integer(forKey: "absent"), 0, label, file: file, line: line)
        XCTAssertFalse(storage.bool(forKey: "absent"), label, file: file, line: line)
        XCTAssertNil(storage.string(forKey: "absent"), label, file: file, line: line)
    }

    /// The image reads every value as the table says, on every platform.
    func testTypedReadsFollowTheAppleTable() {
        assertReads(GoalPreferenceImage(), "image")
    }

    #if canImport(Darwin)
    /// Apple's own `UserDefaults` against the same table: this is the run that confirms the table (see above).
    func testAppleDefaultsAgreeWithTheTable() throws {
        let name = "GoalPreferenceImageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        assertReads(defaults, "UserDefaults")
    }
    #endif

    func testBackupPreservesUnknownPropertyListValuesAcrossBothStorageHosts() throws {
        let name = "GoalPreferenceImageTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let values: [String: Any] = [
            "ai.goals": Data(#"[{"kind":"future","payload":{"x":1}}]"#.utf8),
            "goals.future": ["date": Date(timeIntervalSince1970: 123456), "bytes": Data([0, 255])],
            "goals.frozen": ["2026-10-01", "2026-10-08"],
            "training.restWeekdays": [1, 7], "momentum.stepGoal": 10000,
            "unrelated.secret": "excluded"
        ]
        for (key, value) in values { defaults.set(value, forKey: key) }
        let original = try XCTUnwrap(GoalBackupBundle.encode(from: defaults))
        XCTAssertNotNil(goalBundleContents(original))
        let image = GoalPreferenceImage()
        XCTAssertEqual(GoalBackupBundle.apply(original, to: image), 5)
        XCTAssertNil(image.object(forKey: "unrelated.secret"))
        XCTAssertEqual(goalBundleContents(GoalBackupBundle.encode(from: image)), goalBundleContents(original))
        defaults.removePersistentDomain(forName: name)
        XCTAssertEqual(GoalBackupBundle.apply(try XCTUnwrap(GoalBackupBundle.encode(from: image)), to: defaults), 5)
        XCTAssertEqual(goalBundleContents(GoalBackupBundle.encode(from: defaults)), goalBundleContents(original))
    }

    func testSnapshotDoesNotPublishLaterMutations() {
        let original = GoalPreferenceImage(["goals.limit": 3])
        let snapshot = GoalPreferenceImage(original.dictionaryRepresentation())
        original.set(5, forKey: "goals.limit")
        XCTAssertEqual(snapshot.integer(forKey: "goals.limit"), 3)
        snapshot.removeObject(forKey: "goals.limit")
        XCTAssertEqual(original.integer(forKey: "goals.limit"), 5)
    }
}
