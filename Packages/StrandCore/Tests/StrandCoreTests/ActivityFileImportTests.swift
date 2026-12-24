import XCTest
@testable import StrandCore
import StrandImport
import WhoopStore

/// Several workout files in one go: each becomes one row, a bad file fails alone, and importing again replaces.
final class ActivityFileImportTests: XCTestCase {

    private func gpx(minute: Int) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
          <trk><type>running</type><trkseg>
            <trkpt lat="51.5000" lon="-0.1000"><ele>10.0</ele><time>2026-06-01T10:\(String(format: "%02d", minute)):00Z</time>
              <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>120</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions></trkpt>
            <trkpt lat="51.5010" lon="-0.1000"><ele>20.0</ele><time>2026-06-01T10:\(String(format: "%02d", minute + 1)):00Z</time>
              <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>140</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions></trkpt>
            <trkpt lat="51.5020" lon="-0.1000"><ele>25.0</ele><time>2026-06-01T10:\(String(format: "%02d", minute + 2)):00Z</time>
              <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>160</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions></trkpt>
          </trkseg></trk>
        </gpx>
        """.utf8)
    }

    private func store() async throws -> WhoopStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try await WhoopStore(path: dir.appendingPathComponent("s.sqlite").path)
    }

    func testABatchImportsEachFileAndReportsTheOneThatFailed() async throws {
        let store = try await store()
        let batch = await ActivityFileImport.importFiles([
            .init(name: "a.gpx", data: gpx(minute: 0)),
            .init(name: "notes.txt", data: Data("hello".utf8)),
            .init(name: "b.gpx", data: gpx(minute: 20)),
        ], store: store)
        XCTAssertEqual(batch.importedCount, 2)
        XCTAssertEqual(batch.failedNames, ["notes.txt"])
        XCTAssertEqual(batch.results[1].outcome, .noActivity)
        let rows = try await store.workouts(deviceId: ActivityFileImporter.sourceId, from: 0, to: Int.max, limit: 100)
        XCTAssertEqual(rows.count, 2)
    }

    func testImportingTheSameFileAgainReplacesItsRow() async throws {
        let store = try await store()
        _ = await ActivityFileImport.importFiles([.init(name: "a.gpx", data: gpx(minute: 0))], store: store)
        let again = await ActivityFileImport.importFiles([.init(name: "a.gpx", data: gpx(minute: 0))], store: store)
        XCTAssertEqual(again.importedCount, 1)
        let rows = try await store.workouts(deviceId: ActivityFileImporter.sourceId, from: 0, to: Int.max, limit: 100)
        XCTAssertEqual(rows.count, 1)
    }

    /// Google's own worked example, so Android's `RouteMath.decode` reads what the core writes.
    func testThePolylineIsGooglesFormat() {
        let points = [RoutePoint(lat: 38.5, lon: -120.2), RoutePoint(lat: 40.7, lon: -120.95),
                      RoutePoint(lat: 43.252, lon: -126.453)]
        XCTAssertEqual(ActivityFileImport.encodePolyline(points), "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    }
}
