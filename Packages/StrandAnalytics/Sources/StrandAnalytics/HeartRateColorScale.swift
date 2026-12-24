import Foundation

/// Where a heart rate sits on the one colour scale every pulse curve is drawn with: level 0 at the wearer's
/// resting pulse (blue), 1 to 5 at the lower edge of each heart-rate zone (teal, green, yellow, orange, red).
///
/// Anchored to the person's own zones (`ProfileStore.hrZoneSet`, the one zone resolver) rather than to fixed
/// bpm, so 120 reads calm on a young athlete's chart and hard on someone whose maximum is 150. The levels are
/// computed here so both platforms colour a curve at the same bpm; each draws the level with its own palette.
public enum HeartRateColorScale {
    /// The highest level (zone 5).
    public static let topLevel = 5.0

    /// Fallback resting pulse below zone 1 when none is known: 15 bpm under the zone 1 edge.
    static let restingFallbackGap = 15.0

    /// The bpm at which each level starts: index 0 is the resting pulse, 1...5 the zone lower edges.
    /// Always strictly ascending, so a resting pulse at or above zone 1 is pulled below it.
    public static func anchors(zones: HRZoneSet, restingHR: Double?) -> [Double] {
        let edges = zones.zones.sorted { $0.number < $1.number }.map(\.lower)
        guard edges.count == 5 else { return [] }
        let z1 = edges[0]
        var rest = restingHR.flatMap { $0 > 0 ? $0 : nil } ?? (z1 - restingFallbackGap)
        if rest >= z1 { rest = z1 - 1 }
        return [rest] + edges
    }

    /// The level (0...5, fractional between anchors) for a heart rate. Below the resting pulse is 0, at or
    /// above the zone 5 edge is 5. Empty anchors give 0.
    public static func level(bpm: Double, anchors: [Double]) -> Double {
        guard let first = anchors.first, let last = anchors.last, anchors.count >= 2 else { return 0 }
        if bpm <= first { return 0 }
        if bpm >= last { return Double(anchors.count - 1) }
        for i in 0..<(anchors.count - 1) where bpm < anchors[i + 1] {
            let span = anchors[i + 1] - anchors[i]
            return Double(i) + (span > 0 ? (bpm - anchors[i]) / span : 0)
        }
        return Double(anchors.count - 1)
    }
}
