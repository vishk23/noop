import Foundation

/// What the metric detail draws around its line: the wearer's normal range as an area, a 7-day mean as a
/// second line, and which way the last 30 days went. One place for all three, so the area, the line and
/// the sentence under the chart are read from the same history and cannot tell different stories.
///
/// Pure: dates in, numbers out. It never forecasts; every figure describes readings that exist.
public enum MetricDetailTrend {

    /// The days the mean line averages over, counted back from each reading.
    public static let meanDays = 7
    /// The span the direction sentence looks back over.
    public static let directionDays = 30

    /// Which way the last `directionDays` went, half against half.
    public enum Direction: Equatable, Sendable { case rose, fell, steady }

    /// Where the latest reading sits against the wearer's own spread over the shown window.
    public enum RangeVerdict: Equatable, Sendable { case above, below, inRange }

    /// Inside one standard deviation of the window's mean is "in your range". Needs a week of readings and some
    /// spread; nil otherwise. The detail page's verdict word on both platforms reads this.
    public static func rangeVerdict(latest: Double, window: [Double]) -> RangeVerdict? {
        guard window.count >= 7 else { return nil }
        let mean = window.reduce(0, +) / Double(window.count)
        let variance = window.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(window.count - 1)
        let sd = variance.squareRoot()
        guard sd > 0 else { return nil }
        if latest > mean + sd { return .above }
        if latest < mean - sd { return .below }
        return .inRange
    }

    /// The wearer's normal range: the trusted personal baseline plus or minus `VitalBands.sigmaK` sigma,
    /// the same fold and the same width the vitals grid judges a reading in or out of range by. Nil until
    /// the baseline is trusted, because a range folded from a few nights would be a guess drawn as fact.
    public static func normalRange(history: [Double?], cfg: MetricCfg) -> ClosedRange<Double>? {
        let state = Baselines.foldHistory(history, cfg: cfg)
        guard state.trusted else { return nil }
        let half = VitalBands.sigmaK * Baselines.sigma(state)
        return (state.baseline - half)...(state.baseline + half)
    }

    /// The mean of the readings in the `meanDays` days up to and including each reading's own day.
    /// A reading with fewer than three in its window gets no mean point, so the line starts once it means
    /// something and breaks where the data does.
    public static func rollingMean(_ points: [(date: Date, value: Double)]) -> [(date: Date, value: Double)] {
        let sorted = points.sorted { $0.date < $1.date }
        let span = Double(meanDays) * 86_400
        var out: [(date: Date, value: Double)] = []
        var lo = 0
        var sum = 0.0
        for (i, p) in sorted.enumerated() {
            sum += p.value
            while sorted[lo].date.timeIntervalSince(p.date) <= -span {
                sum -= sorted[lo].value
                lo += 1
            }
            let n = i - lo + 1
            if n >= 3 { out.append((p.date, sum / Double(n))) }
        }
        return out
    }

    /// The last `directionDays` days, the later half against the earlier one (`TrendWindow.change`).
    /// Steady when the move is smaller than half the spread of the readings themselves: a shift inside
    /// the day-to-day wobble is not a direction. Nil when either half is too thin to compare.
    public static func direction(_ points: [(date: Date, value: Double)], now: Date) -> Direction? {
        let span = Double(directionDays) * 86_400
        let start = now.addingTimeInterval(-span)
        let cut = now.addingTimeInterval(-span / 2)
        let window = points.filter { $0.date > start && $0.date <= now }
        guard let change = TrendWindow.change(of: window.map { (key: $0.date, value: $0.value) },
                                              after: start, cut: cut,
                                              minimumReadings: TrendWindow.minimumReadings(forSpan: directionDays))
        else { return nil }
        let values = window.map(\.value)
        let mean = values.reduce(0, +) / Double(values.count)
        let sd = (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(1, values.count - 1))).squareRoot()
        if abs(change.absolute) < 0.5 * sd { return .steady }
        return change.absolute > 0 ? .rose : .fell
    }
}
