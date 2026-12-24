import Foundation

// WorkoutRecordingTimeline+Route.swift — the same distance splits the iPhone records live, rebuilt from a route the
// phone stored point by point (Android keeps each GPS workout's points with their times). The points are fed through
// `recordDistance` exactly as live fixes are, so a split boundary is interpolated only inside one measured leg.
// A gap longer than `gapSeconds` between two points is unknown movement: the next point starts a new segment, the
// section it falls in is marked as a measurement gap, and the gap's time does not count as active time (a stored
// route holds no pause marks, and a pause is the usual reason for a gap).
//
// Analysis migration required: no. Worked out when a workout is opened, nothing stored.

extension WorkoutRecordingTimeline {
    public static let routeGapSeconds = 30.0

    public static func fromRoute(points: [(seconds: Double, lat: Double, lon: Double)],
                                 heartRate: [(seconds: Double, bpm: Int)] = [], splitLengthM: Double,
                                 gapSeconds: Double = routeGapSeconds) -> (timeline: WorkoutRecordingTimeline, activeSeconds: Double) {
        var timeline = WorkoutRecordingTimeline(splitLengthM: splitLengthM)
        let sorted = points.filter { $0.seconds.isFinite && $0.lat.isFinite && $0.lon.isFinite }.sorted { $0.seconds < $1.seconds }
        guard let first = sorted.first else { return (timeline, 0) }
        var meters = 0.0, segment = 0, skipped = 0.0
        var previous = first
        // Active seconds at a raw time: the time since the start, less the gaps counted out so far.
        var gapsBefore: [(at: Double, length: Double)] = []
        timeline.recordDistance(0, at: 0, segment: 0)
        for p in sorted.dropFirst() {
            let dt = p.seconds - previous.seconds
            guard dt > 0 else { continue }
            if dt > gapSeconds {
                segment += 1
                skipped += dt
                gapsBefore.append((at: p.seconds, length: dt))
            } else {
                meters += haversine(previous.lat, previous.lon, p.lat, p.lon)
            }
            timeline.recordDistance(meters, at: p.seconds - first.seconds - skipped, segment: segment)
            previous = p
        }
        for h in heartRate.sorted(by: { $0.seconds < $1.seconds }) where h.seconds >= first.seconds && h.seconds <= previous.seconds {
            let removed = gapsBefore.filter { $0.at <= h.seconds }.map(\.length).reduce(0, +)
            timeline.recordHeartRate(h.bpm, at: max(0, h.seconds - first.seconds - removed))
        }
        return (timeline, previous.seconds - first.seconds - skipped)
    }

    static func haversine(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, a.squareRoot()))
    }
}
