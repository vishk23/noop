import Foundation

/// The figures under the "Your day" heart card, from last night's sleep to now: the resting pulse, the lowest
/// pulse while asleep, the peak with its time, and today's stress (the latest scored level and how long it was
/// high). One resolver over one supplied clock, so the card and anything beside it cannot disagree.
public struct DayHeartSummary: Equatable, Sendable {
    public let restingBpm: Double?
    public let asleepLowBpm: Double?
    public let peakBpm: Double?
    public let peakTs: Int?
    /// The latest scored stress level (0...3) from the last two hours, or nil when none is that recent.
    public let stressNow: Double?
    /// Minutes of today's scored stress at or above the high band (`DaytimeStress.highBandFloor`).
    public let highStressMinutes: Int

    /// How old the latest stress point may be and still be "now".
    public static let stressNowWindowSeconds = 2 * 3_600

    public init(restingBpm: Double?, asleepLowBpm: Double?, peakBpm: Double?, peakTs: Int?,
                stressNow: Double?, highStressMinutes: Int) {
        self.restingBpm = restingBpm
        self.asleepLowBpm = asleepLowBpm
        self.peakBpm = peakBpm
        self.peakTs = peakTs
        self.stressNow = stressNow
        self.highStressMinutes = highStressMinutes
    }

    /// - Parameters:
    ///   - samples: the window's pulse as (unix seconds, bpm), any order.
    ///   - sleep: last night's sleep span (unix seconds), when there is one.
    ///   - restingBpm: the day's stored resting pulse (the same value the Health tab shows).
    ///   - stress: today's stress timeline (`DaytimeStress.HourPoint`, half-hour steps).
    ///   - now: the one clock the card reads.
    public static func make(samples: [(ts: Int, bpm: Double)], sleep: ClosedRange<Int>?, restingBpm: Double?,
                            stress: [DaytimeStress.HourPoint], now: Int) -> DayHeartSummary {
        let valid = samples.filter { $0.bpm > 0 && $0.ts <= now }
        let asleep = sleep.map { span in valid.filter { span.contains($0.ts) }.map(\.bpm).min() } ?? nil
        // The latest of equal peaks: the one nearest now is the one a wearer remembers.
        let peak = valid.max { $0.bpm < $1.bpm || ($0.bpm == $1.bpm && $0.ts < $1.ts) }
        let scored = stress.filter { $0.level != nil && $0.startTs <= now }
        let latest = scored.max { $0.startTs < $1.startTs }
        let stressNow = latest.flatMap { now - $0.startTs <= stressNowWindowSeconds ? $0.level : nil }
        let highPoints = scored.filter { ($0.level ?? 0) >= DaytimeStress.highBandFloor }.count
        return DayHeartSummary(restingBpm: restingBpm.flatMap { $0 > 0 ? $0 : nil }, asleepLowBpm: asleep,
                               peakBpm: peak?.bpm, peakTs: peak?.ts, stressNow: stressNow,
                               highStressMinutes: highPoints * DaytimeStress.timelineStepSeconds / 60)
    }
}
