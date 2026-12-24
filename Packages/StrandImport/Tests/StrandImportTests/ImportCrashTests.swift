import XCTest
import GRDB
import ZIPFoundation
@testable import StrandImport

/// An import must never crash, whatever the file holds: absurd numbers are skipped or bounded.
final class ImportCrashTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for d in tempDirs { try? FileManager.default.removeItem(at: d) }
        tempDirs = []
        super.tearDown()
    }

    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("import-crash-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        tempDirs.append(d)
        return d
    }

    // MARK: Spreadsheet program

    private func xlsx(sheet: String) throws -> Data {
        let url = tempDir().appendingPathComponent("p.xlsx")
        let archive = try Archive(url: url, accessMode: .create)
        let data = Data(sheet.utf8)
        try archive.addEntry(with: "xl/worksheets/sheet1.xml", type: .file,
                             uncompressedSize: Int64(data.count), compressionMethod: .deflate) { position, size in
            data.subdata(in: Int(position) ..< Int(position) + size)
        }
        return try Data(contentsOf: url)
    }

    private func cell(_ ref: String, _ text: String) -> String {
        "<c r=\"\(ref)\" t=\"inlineStr\"><is><t>\(text)</t></is></c>"
    }

    func testAHugeColumnLabelIsNotACrash() throws {
        let sheet = "<worksheet><sheetData><row>\(cell("A1", "Exercise"))</row>"
            + "<row>\(cell("A2", "Squat"))\(cell(String(repeating: "Z", count: 40) + "2", "x"))</row>"
            + "</sheetData></worksheet>"
        let r = try LiftProgramSheetImporter.parse(data: xlsx(sheet: sheet))
        XCTAssertEqual(r.programs.first?.lines.first?.exercise, "Squat")
    }

    /// Thousands of cells each placed at the last column would expand to billions of empty cells.
    func testFarColumnsCannotExpandWithoutBound() throws {
        var rows = "<row>\(cell("A1", "Exercise"))</row>"
        for i in 2...20_000 { rows += "<row>\(cell("XFD\(i)", "x"))</row>" }
        let data = try xlsx(sheet: "<worksheet><sheetData>\(rows)</sheetData></worksheet>")
        let started = Date()
        _ = try? LiftProgramSheetImporter.parse(data: data)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
    }

    func testAbsurdProgramNumbersAreNotACrash() throws {
        let huge = "1" + String(repeating: "0", count: 400)
        let csv = "Exercise,Sets,Reps,Rest,Max RPE\nSquat,\(huge),\(huge),\(huge),\(huge)\n"
        let line = try XCTUnwrap(LiftProgramSheetImporter.parse(data: Data(csv.utf8)).programs.first?.lines.first)
        XCTAssertNil(line.targetSets)
        XCTAssertNil(line.targetReps)
        XCTAssertNil(line.restSec)
        XCTAssertNil(line.targetMaxRpe)
    }

    // MARK: CSV time zone

    func testAnAbsurdTimeZoneIsNotACrash() {
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("UTC+999999999999999999:00"), 0)
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("UTC+99999999999999999:00"), 0)
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("+99999999999999999999"), 0)
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("+25:00"), 0, "no zone is more than 18 hours from UTC")
        XCTAssertNotNil(WhoopTime.parse("2026-01-01 10:00:00", offsetMinutes: Int.max))
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("UTC-05:00"), -300)
        XCTAssertEqual(WhoopTime.tzOffsetMinutes("+0530"), 330)
    }

    // MARK: Oura CSV

    func testAbsurdOuraNumbersAreNotACrash() {
        let csv = """
        day,steps,readiness_score,sleep_score,score,temperature_deviation,average_resting_heart_rate,total_sleep_duration,bedtime_start,bedtime_end
        2026-01-01,1e300,1e300,1e300,1e300,0.1,1e300,28800,2025-12-31T23:00:00+00:00,2026-01-01T07:00:00+00:00
        """
        let (days, sleeps) = OuraExportParser.parseCSV(["dailyreadiness.csv": Data(csv.utf8)])
        XCTAssertEqual(days.count, 1)
        XCTAssertNil(days.first?.steps)
        XCTAssertNil(days.first?.readinessScore)
        XCTAssertNil(sleeps.first?.lowestHr)
    }

    // MARK: Liftosaur

    func testAbsurdLiftosaurRepsAreNotACrash() {
        let json = """
        { "history": [ { "startTime": 1748772000000, "endTime": 1748775600000, "entries": [
          { "sets": [ { "weight": 80, "completedReps": 9223372036854775807 },
                      { "weight": 80, "completedReps": 9223372036854775807 },
                      { "weight": 80, "completedReps": 5 } ] } ] } ] }
        """
        let r = LiftingImporter.parseLiftosaur(data: Data(json.utf8))
        XCTAssertEqual(r.sessions.first?.setCount, 1)
    }

    // MARK: Fitbit

    func testAbsurdFitbitStepsAreNotACrash() {
        let json = """
        [ { "dateTime": "01/02/26 10:00:00", "value": "9000000000000000000" },
          { "dateTime": "01/02/26 10:01:00", "value": "9000000000000000000" },
          { "dateTime": "01/02/26 10:02:00", "value": "120" } ]
        """
        let (days, _) = FitbitExportParser.parse(["steps-2026-01-02.json": Data(json.utf8)])
        XCTAssertEqual(days.first?.steps, 120)
    }

    // MARK: Mi Fitness

    func testAMiFitnessRowWithTextWhereNumbersBelongIsSkipped() throws {
        let url = tempDir().appendingPathComponent("8281032873.db")
        let dbq = try DatabaseQueue(path: url.path)
        try dbq.write { db in
            try db.execute(sql: """
                CREATE TABLE steps_day (sid TEXT, key TEXT, time, value TEXT, zone_offset, time_zero INTEGER,
                    deleted INTEGER DEFAULT 0)
                """)
            try db.execute(sql: "INSERT INTO steps_day (sid, time, value, zone_offset) VALUES ('a', 'noon', '{\"steps\": 5}', 0)")
            try db.execute(sql: "INSERT INTO steps_day (sid, time, value, zone_offset) VALUES ('a', 1e300, '{\"steps\": 6}', 0)")
            try db.execute(sql: "INSERT INTO steps_day (sid, time, value, zone_offset) VALUES ('a', 1742601600, '{\"steps\": 7}', 9223372036854775807)")
            try db.execute(sql: "INSERT INTO steps_day (sid, time, value, zone_offset) VALUES (x'00ff', 1742601600, '{\"steps\": 8421}', 0)")
            try db.execute(sql: "CREATE TABLE steps (sid TEXT, key TEXT, time INTEGER, value TEXT, zone_offset INTEGER, time_zero INTEGER, deleted INTEGER DEFAULT 0)")
        }
        let result = try XiaomiBandImporter().import(from: url)
        XCTAssertEqual(result.days.first { $0.day == "2025-03-22" }?.steps, 8421)
    }

    // MARK: Route export

    func testAbsurdRouteFiguresAreNotACrash() {
        for distance in [1e300, .infinity, .nan, -5] {
            let data = RouteExporter.buildFit(route: [], startTs: Int.min, endTs: Int.max, sport: "running",
                                              distanceM: distance)
            XCTAssertFalse(data.isEmpty)
        }
        XCTAssertEqual(RouteExporter.interpolatedTimes(3, Int.min, Int.max).count, 3)
    }
}
