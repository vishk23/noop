import Foundation
import StrandAnalytics

/// `workout.splits`: a stored GPS workout's distance splits for Android's session page, rebuilt in the core from the
/// route points (`WorkoutRecordingTimeline.fromRoute`), the same sections and words as the iPhone's
/// `WorkoutRecordingSectionsView`. Every kilometre (or mile) with its time, its pace and its average heart rate;
/// a section with a gap in the route says so instead of a pace.
enum CoreWorkoutSplits {
    struct Row: Encodable { var index: Int, distance: String, time: String, pace: String?, bpm: String?, note: String? }
    struct Output: Encodable { var title: String, rows: [Row] }

    /// `points` are (milliseconds, latitude, longitude); `heartRate` (seconds, bpm).
    static func splits(points: [(ms: Double, lat: Double, lon: Double)], heartRate: [(seconds: Double, bpm: Int)],
                       imperial: Bool) -> Output {
        let length = imperial ? 1609.344 : 1000
        let built = WorkoutRecordingTimeline.fromRoute(points: points.map { (seconds: $0.ms / 1000, lat: $0.lat, lon: $0.lon) },
                                                       heartRate: heartRate, splitLengthM: length)
        let rows = built.timeline.sections(at: built.activeSeconds).map { s -> Row in
            let distance = (s.distanceM ?? 0) / length
            let d = distance.formatted(.number.precision(.fractionLength(0...2))) + (imperial ? " mi" : " km")
            let pace = s.speedMps.map { RunTimesText.time(length / $0) + (imperial ? " /mi" : " /km") }
            return Row(index: s.index, distance: d, time: RunTimesText.time(s.duration),
                       pace: s.interrupted ? nil : pace, bpm: built.timeline.averageBpm(in: s).map(GuidedWorkoutText.bpm),
                       note: s.interrupted ? GuidedWorkoutText.measurementGap : (s.partial ? GuidedWorkoutText.lastSection : nil))
        }
        return Output(title: GuidedWorkoutText.splitsTitle, rows: rows)
    }

    /// `workout.personalBest`: a recorded route against the earlier routes of the same sport, as iOS compares a
    /// finished recording (`Repository.personalBest`). The note for the messages page when its best measured split
    /// beats every earlier comparable one; `kind` nil otherwise, and for the first qualifying recording.
    struct Best: Encodable {
        let kind: String?
        let id: String?
        let numbers: [String: Double]
    }

    static func personalBest(sport: String, startTs: Int, points: [(ms: Double, lat: Double, lon: Double)],
                             previous: [[(ms: Double, lat: Double, lon: Double)]], imperial: Bool) -> Best {
        let length = imperial ? 1609.344 : 1000
        func candidate(_ route: [(ms: Double, lat: Double, lon: Double)]) -> WorkoutPersonalBest.Candidate? {
            let built = WorkoutRecordingTimeline.fromRoute(points: route.map { (seconds: $0.ms / 1000, lat: $0.lat, lon: $0.lon) },
                                                           heartRate: [], splitLengthM: length)
            return WorkoutPersonalBest.candidate(timeline: built.timeline, sport: sport)
        }
        guard let current = candidate(points) else { return Best(kind: nil, id: nil, numbers: [:]) }
        // A malformed or gapped older route makes no comparison, never a false record.
        let best = previous.compactMap(candidate).filter { WorkoutPersonalBest.comparable(current, $0) }
            .min { $0.seconds < $1.seconds }
        guard let result = WorkoutPersonalBest.improvement(current: current, previous: best) else {
            return Best(kind: nil, id: nil, numbers: [:])
        }
        let m = AppMessageText.personalBestMessage(recordingStart: startTs, seconds: result.current.seconds,
                                                   previousSeconds: result.previous.seconds, meters: result.current.meters)
        return Best(kind: m.kind.rawValue, id: m.id, numbers: m.numbers)
    }
}
