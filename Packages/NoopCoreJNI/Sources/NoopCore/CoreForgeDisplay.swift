import Foundation
import StrandAnalytics

/// The display figures the Forge pages share with iOS, for Android: pulse colour levels (`HeartRateColorScale`),
/// the "Your day" heart summary (`DayHeartSummary`) and the metric detail's normal range, 7-day mean and 30-day
/// direction (`MetricDetailTrend`). Pure over what the page hands in; nothing is read or stored here.
public enum CoreForgeDisplay {
    public struct Levels: Encodable { public let levels: [Double] }

    /// The colour level (0 to 5) of each bpm, anchored at the resting pulse and the five zone lower edges.
    public static func pulseLevels(bpm: [Double], zoneLowerBpm: [Double], restingHR: Double?) -> Levels {
        // The page's own zone edges (Android reads them from the same zone resolver as everything else there),
        // rebuilt as a zone set: only each zone's lower edge feeds the anchors.
        let edges = zoneLowerBpm.sorted()
        let zones = HRZoneSet(zones: edges.enumerated().map { i, lower in
            HRZone(number: i + 1, lower: lower, upper: i + 1 < edges.count ? edges[i + 1] : lower + 20,
                   lowerPct: 0, upperPct: 0)
        }, maxHR: (edges.last ?? 180) + 20, source: "android")
        let anchors = HeartRateColorScale.anchors(zones: zones, restingHR: restingHR)
        return Levels(levels: bpm.map { HeartRateColorScale.level(bpm: $0, anchors: anchors) })
    }

    public struct DaySummary: Encodable {
        public let restingBpm: Double?
        public let asleepLowBpm: Double?
        public let peakBpm: Double?
        public let peakTs: Int?
        public let stressNow: Double?
        public let highStressMinutes: Int
    }

    public static func daySummary(samples: [(ts: Int, bpm: Double)], sleep: ClosedRange<Int>?, restingBpm: Double?,
                                  stress: [(startTs: Int, level: Double?)], now: Int) -> DaySummary {
        let points = stress.map { DaytimeStress.HourPoint(hour: 0, startTs: $0.startTs, level: $0.level,
                                                          meanHR: nil, rmssd: nil) }
        let s = DayHeartSummary.make(samples: samples, sleep: sleep, restingBpm: restingBpm, stress: points, now: now)
        return DaySummary(restingBpm: s.restingBpm, asleepLowBpm: s.asleepLowBpm, peakBpm: s.peakBpm, peakTs: s.peakTs,
                          stressNow: s.stressNow, highStressMinutes: s.highStressMinutes)
    }

    public struct DetailTrend: Encodable {
        public let normalLow: Double?
        public let normalHigh: Double?
        /// [[unix seconds, value], ...]
        public let mean: [[Double]]
        /// "rose", "fell", "steady", or nil when the last 30 days are too thin.
        public let direction: String?
    }

    /// [metricKey] picks the normal range's baseline ("hrv", "rhr"; any other has none, as on iOS).
    public static func detailTrend(metricKey: String, points: [(date: Date, value: Double)], now: Date) -> DetailTrend {
        let cfg: MetricCfg?
        switch metricKey {
        case "hrv": cfg = Baselines.hrvCfg
        case "rhr": cfg = Baselines.restingHRCfg
        default: cfg = nil
        }
        let band = cfg.flatMap { MetricDetailTrend.normalRange(history: points.map { $0.value }, cfg: $0) }
        let mean = MetricDetailTrend.rollingMean(points).map { [$0.date.timeIntervalSince1970, $0.value] }
        let direction: String? = MetricDetailTrend.direction(points, now: now).map {
            switch $0 { case .rose: "rose"; case .fell: "fell"; case .steady: "steady" }
        }
        return DetailTrend(normalLow: band?.lowerBound, normalHigh: band?.upperBound, mean: mean, direction: direction)
    }

    public struct Runs: Encodable { public let runs: [[String]] }

    /// The night's stage runs smoothed for display (`StageRunSmoothing`), as the iOS stage lanes draw them.
    /// Encoded as [[stage, start, end], ...] with the numbers as strings, so the JSON keeps one element type.
    public static func smoothStages(_ runs: [StageRunSmoothing.Run], minDuration: Double) -> Runs {
        Runs(runs: StageRunSmoothing.smooth(runs, minDuration: minDuration).map {
            [$0.stage, String($0.start), String($0.end)]
        })
    }

    public struct Verdict: Encodable { public let verdict: String? }

    /// The detail page's verdict word (`MetricDetailTrend.rangeVerdict`): "above", "below", "in" or nil.
    public static func rangeVerdict(latest: Double, window: [Double]) -> Verdict {
        Verdict(verdict: MetricDetailTrend.rangeVerdict(latest: latest, window: window).map {
            switch $0 { case .above: "above"; case .below: "below"; case .inRange: "in" }
        })
    }

    public struct NeedGap: Encodable { public let signedMinutes: Int? }

    /// The night against its need (`SleepNeedGap`): signed minutes, 0 on the need, nil when either figure is missing.
    public static func needGap(asleepMin: Double, needMin: Double) -> NeedGap {
        NeedGap(signedMinutes: SleepNeedGap.resolve(asleepMin: asleepMin, needMin: needMin)?.signedMinutes)
    }

    public struct UsualBand: Encodable {
        public let band: String
        public let basis: String
        public let nights: Int
        public let low: Double
        public let high: Double
        public let usual: Double?
        /// The value, the band and the usual on one 0 to 100 track (`DriverUsualRange.place`, as iOS draws it).
        public let position: Double
        public let bandLow: Double
        public let bandHigh: Double
        public let usualPosition: Double?
    }

    /// A nightly vital on the wearer's usual band (`VitalReadout.usualBand(key:)`), placed on the heart page's
    /// track. Nil for a key without a band. `history` is the vital's calendar series before the shown night.
    public static func usualBand(key: String, value: Double, history: [Double?]) -> UsualBand? {
        guard let band = VitalReadout.usualBand(key: key, value: value, history: history) else { return nil }
        let placed = DriverUsualRange.place(value, low: band.low, high: band.high)
        return UsualBand(band: band.result.band.rawValue, basis: band.result.basis.rawValue, nights: band.result.nights,
                         low: band.low, high: band.high, usual: band.usual,
                         position: placed.position, bandLow: placed.band.lowerBound, bandHigh: placed.band.upperBound,
                         usualPosition: band.usualPosition(onTrack: placed.band))
    }
}
