import XCTest
@testable import StrandImport

/// Only the recorded track forms the route; planned route points and waypoints are a fallback for a
/// file without a track, never added to one.
final class GpxRouteSelectionTests: XCTestCase {
    private let track = """
      <trk><trkseg>
        <trkpt lat="51.5000" lon="-0.1000"><time>2026-06-01T10:00:00Z</time></trkpt>
        <trkpt lat="51.5010" lon="-0.1000"><time>2026-06-01T10:01:00Z</time></trkpt>
        <trkpt lat="51.5020" lon="-0.1000"><time>2026-06-01T10:02:00Z</time></trkpt>
      </trkseg></trk>
    """
    private let waypoint = """
      <wpt lat="52.0000" lon="0.5000"><time>2026-06-01T10:00:30Z</time><name>Cafe</name></wpt>
    """
    private let route = """
      <rte>
        <rtept lat="51.6000" lon="-0.2000"><time>2026-06-01T09:00:00Z</time></rtept>
        <rtept lat="51.7000" lon="-0.2000"><time>2026-06-01T09:10:00Z</time></rtept>
      </rte>
    """

    private func activity(_ body: String) throws -> ActivityFile {
        let gpx = "<?xml version=\"1.0\"?><gpx version=\"1.1\">\(body)</gpx>"
        return try XCTUnwrap(ActivityFileImporter.parse(data: Data(gpx.utf8), filename: "a.gpx").activity)
    }

    func testWaypointsAndRoutePointsStayOutOfATrack() throws {
        let a = try activity(waypoint + route + track)
        XCTAssertEqual(a.gpsPointCount, 3)
        XCTAssertEqual(try XCTUnwrap(a.distanceM), 222, accuracy: 30)
        XCTAssertEqual(a.durationS, 120)
    }

    func testRoutePointsAreUsedWhenThereIsNoTrack() throws {
        let a = try activity(waypoint + route)
        XCTAssertEqual(a.gpsPointCount, 2)
        XCTAssertEqual(a.durationS, 600)
    }
}
