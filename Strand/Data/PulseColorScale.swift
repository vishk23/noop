import Foundation
import StrandAnalytics
import WhoopStore

/// The bpm → colour level every pulse curve is drawn with (`OverviewHRChart(pulseLevel:)`), from the one
/// zone resolver (`ProfileStore.hrZoneSet`) and the latest stored resting pulse. The levels themselves are the
/// core's (`HeartRateColorScale`), so Android colours the same bpm the same way.
@MainActor
enum PulseColorScale {
    static func level(profile: ProfileStore, days: [DailyMetric]) -> (Double) -> Double {
        let resting = days.last(where: { ($0.restingHr ?? 0) > 0 })?.restingHr.map(Double.init)
        let anchors = HeartRateColorScale.anchors(zones: profile.hrZoneSet, restingHR: resting)
        return { HeartRateColorScale.level(bpm: $0, anchors: anchors) }
    }
}
