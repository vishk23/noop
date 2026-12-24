import Foundation
import WhoopStore

/// The wearer's usual range for one sleep stage, and where a night's minutes of it fall against that range.
///
/// The stages graph (the Mac's "Stage breakdown" timeline, and the same graph on the iPhone and Android Sleep
/// pages) answers a tap on a stage with "REM 2h 45m · typically 1h 50m to 2h 20m, above your usual". The range
/// is the middle half of the stored nights (the 25th to the 75th percentile) over the last thirty, so one odd
/// night does not move it. It used to be worked out inside two Mac views, each with its own copy; it lives here
/// so every screen that states it, Android's included, reads the one resolver.
public enum StageTypicalRange {

    /// A stage as the core's night wire names it (`CoreRead.Night.Minutes`): "wake", "light", "deep", "rem".
    public enum Stage: String, CaseIterable, Sendable {
        case wake, light, deep, rem
    }

    /// One stored night, as the range reads it. Day rows come in different shapes on each platform, so the
    /// range takes only these five figures.
    public struct NightRow: Equatable, Sendable {
        public let asleepMin: Double?
        public let lightMin: Double?
        public let deepMin: Double?
        public let remMin: Double?
        /// The stored efficiency, as a fraction or a percentage (import paths deliver both).
        public let efficiency: Double?
        /// The day the night is filed under ("yyyy-MM-dd", the wake day), when the caller knows it; only a
        /// range asked `before` a day needs it.
        public let day: String?

        public init(asleepMin: Double?, lightMin: Double?, deepMin: Double?, remMin: Double?, efficiency: Double?,
                    day: String? = nil) {
            self.day = day
            self.asleepMin = asleepMin
            self.lightMin = lightMin
            self.deepMin = deepMin
            self.remMin = remMin
            self.efficiency = efficiency
        }
    }

    public struct Range: Equatable, Sendable {
        /// The 25th percentile of the stage's minutes over the nights read.
        public let lo: Double
        /// The 75th percentile.
        public let hi: Double
        public let mean: Double
    }

    /// Where a night's minutes fall against the range: above its top, below its bottom, or inside it.
    public enum Verdict: String, Sendable {
        case above, below, about
    }

    public static func rows(_ days: [DailyMetric]) -> [NightRow] {
        days.map { NightRow(asleepMin: $0.totalSleepMin, lightMin: $0.lightMin, deepMin: $0.deepMin,
                            remMin: $0.remMin, efficiency: $0.efficiency, day: $0.day) }
    }

    /// The stage's usual range over the last thirty stored nights (pass nil for time asleep), or nil below five
    /// nights with a value: a range drawn from a few nights would be a number pretending to be a baseline.
    ///
    /// With `before` (the wake day of the night on screen) only the nights filed before that day count, so a
    /// night from two months ago is measured against the month that led up to it, and no night against itself.
    /// A row without a day cannot be placed and is left out then.
    /// Awake is not a stored daily column, so it is derived from time asleep and efficiency (time in bed less
    /// time asleep); an efficiency at or below 30 % is read as a broken value and skipped.
    public static func range(_ stage: Stage?, nights: [NightRow], before: String? = nil) -> Range? {
        let earlier = before.map { cutoff in nights.filter { ($0.day ?? cutoff) < cutoff } } ?? nights
        let values: [Double] = earlier.suffix(NightSummaryFacts.typicalNights).compactMap { night in
            switch stage {
            case nil:     return night.asleepMin
            case .light?: return night.lightMin
            case .deep?:  return night.deepMin
            case .rem?:   return night.remMin
            case .wake?:
                guard let asleep = night.asleepMin, asleep > 0, var e = night.efficiency, e > 0 else { return nil }
                if e > 1.5 { e /= 100 }   // efficiency arrives as % on some import paths
                guard e > 0.3, e <= 1 else { return nil }
                return asleep * (1 - e) / e
            }
        }.filter { $0 > 0 }.sorted()
        guard values.count >= NightSummaryFacts.minimumNightsForTypical else { return nil }
        func percentile(_ p: Double) -> Double {
            let idx = p * Double(values.count - 1)
            let l = Int(idx.rounded(.down)), u = Int(idx.rounded(.up))
            let frac = idx - Double(l)
            return values[l] * (1 - frac) + values[u] * frac
        }
        let mean = values.reduce(0, +) / Double(values.count)
        return Range(lo: percentile(0.25), hi: percentile(0.75), mean: mean)
    }

    /// The same, from the stored day rows the Apple screens already hold.
    public static func range(_ stage: Stage?, days: [DailyMetric], before: String? = nil) -> Range? {
        range(stage, nights: rows(days), before: before)
    }

    public static func verdict(minutes: Double, range: Range) -> Verdict {
        if minutes > range.hi { return .above }
        if minutes < range.lo { return .below }
        return .about
    }
}
