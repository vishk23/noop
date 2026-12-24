import Foundation

/// Trends' "What changed": every key measure's mean over the last span against the same span before it,
/// ranked by how far it moved, with a verdict on whether that move is good for the wearer, the one measure
/// the summary names and the word for the span as a whole.
///
/// One answer for both phones. The Android card used to work this out again from five measures with plain
/// means and no coverage rule, and in a split stretch it named a different measure from the iPhone. Both
/// screens now read the rows, the lead and the headline from here, and only the wording stays with them.
///
/// Pure: the caller reads each measure's daily series (`StoreReader.exploreSeries` on both platforms) and
/// passes it in with today's day key, so the store and the clock are each read once, by the caller.
public enum WhatChanged {

    /// Whether a move helps the wearer. `neutral` is a real move of a measure where neither way is better.
    public enum Verdict: String, Sendable, Codable {
        case better, worse, steady, neutral
    }

    /// The span in one word: more measures got better, more got worse, as many each way, or none moved.
    public enum Headline: String, Sendable, Codable {
        case strong, tougher, mixed, steady
    }

    /// A measure, where it is read from, and which way is good (nil: neither way is better).
    public struct Measure: Equatable, Sendable {
        public let key: String
        public let source: String
        public let higherIsBetter: Bool?

        public init(key: String, source: String, higherIsBetter: Bool?) {
            self.key = key
            self.source = source
            self.higherIsBetter = higherIsBetter
        }
    }

    /// The strap's catalog source and the typed weigh-ins' projection, as the store names them.
    public static let strapSource = "my-whoop"
    public static let weightSource = "noop-weight"

    /// The measures the summary compares, in the order a tie in size of move keeps.
    public static let measures: [Measure] = [
        Measure(key: "recovery", source: strapSource, higherIsBetter: true),
        Measure(key: "hrv", source: strapSource, higherIsBetter: true),
        Measure(key: "rhr", source: strapSource, higherIsBetter: false),
        Measure(key: "sleep_total_min", source: strapSource, higherIsBetter: true),
        Measure(key: "sleep_consistency", source: strapSource, higherIsBetter: true),
        Measure(key: "resp_rate", source: strapSource, higherIsBetter: nil),
        Measure(key: "stress", source: strapSource, higherIsBetter: false),
        Measure(key: "steps", source: strapSource, higherIsBetter: true),
        Measure(key: "strain", source: strapSource, higherIsBetter: nil),
        Measure(key: "weight", source: weightSource, higherIsBetter: nil),
    ]

    /// Moves smaller than this share read as steady: day-to-day noise, not a change.
    public static let deadband = 0.02

    /// Days of history a span needs read: both spans and today.
    public static func readDays(forSpan span: Int) -> Int { span * 2 + 1 }

    /// One measure that could be compared.
    public struct Row: Equatable, Sendable {
        public let key: String
        public let source: String
        /// The daily values of both spans, oldest first; `split` is the first index of the recent span.
        public let values: [Double]
        public let split: Int
        public let beforeMean: Double
        public let nowMean: Double
        /// Relative change, -1...+inf.
        public let change: Double
        public let verdict: Verdict
    }

    /// The rows, largest move first, with the measure the summary names and the span's word.
    public struct Summary: Equatable, Sendable {
        public let rows: [Row]
        /// Index into `rows` of the measure the headline names, nil when nothing moved either way.
        public let leadIndex: Int?
        public let headline: Headline

        public var lead: Row? { leadIndex.map { rows[$0] } }
        public var better: Int { rows.filter { $0.verdict == .better }.count }
        public var worse: Int { rows.filter { $0.verdict == .worse }.count }
        public var steady: Int { rows.count - better - worse }
    }

    /// Every measure that has both spans covered, compared and ranked.
    ///
    /// - Parameters:
    ///   - series: each measure's daily series by measure key; a measure absent here is left out.
    ///   - span: days in each half.
    ///   - today: today's local day key (`yyyy-MM-dd`).
    public static func summarize(series: [String: [(day: String, value: Double)]], span: Int, today: String,
                                 measures: [Measure] = WhatChanged.measures) -> Summary {
        var ranked: [(order: Int, row: Row)] = []
        for (order, measure) in measures.enumerated() {
            guard let s = series[measure.key], let row = row(measure, series: s, span: span, today: today) else { continue }
            ranked.append((order, row))
        }
        // Largest move first; a tie keeps the table's order, so the ranking never depends on the sort.
        ranked.sort { abs($0.row.change) != abs($1.row.change) ? abs($0.row.change) > abs($1.row.change)
                                                               : $0.order < $1.order }
        let rows = ranked.map(\.row)
        let resolved = resolve(verdicts: rows.map(\.verdict))
        return Summary(rows: rows, leadIndex: resolved.leadIndex, headline: resolved.headline)
    }

    /// The span's word and the measure it names, from the verdicts in ranked order.
    ///
    /// The one place that picks "the" measure: the first that moved the way most of them moved, and in a
    /// split stretch the first that got better. The headline and every line under it that speaks about the
    /// measure read this index, so no two of them can name different measures.
    public static func resolve(verdicts: [Verdict]) -> (leadIndex: Int?, headline: Headline) {
        let better = verdicts.indices.filter { verdicts[$0] == .better }
        let worse = verdicts.indices.filter { verdicts[$0] == .worse }
        if better.count > worse.count { return (better.first, .strong) }
        if worse.count > better.count { return (worse.first, .tougher) }
        guard let lead = better.first ?? worse.first else { return (nil, .steady) }
        return (lead, .mixed)
    }

    /// One measure's move over `span` days against the span before, or nil when either half is too thin.
    public static func row(_ measure: Measure, series: [(day: String, value: Double)], span: Int,
                           today: String) -> Row? {
        guard let moved = change(series: series, span: span, today: today), let share = moved.relative,
              let cutKey = dayKey(today, minus: span), let startKey = dayKey(today, minus: 2 * span)
        else { return nil }
        let ordered = series.filter { $0.day > startKey }.sorted { $0.day < $1.day }
        let split = ordered.firstIndex { $0.day > cutKey } ?? ordered.count
        return Row(key: measure.key, source: measure.source, values: ordered.map(\.value), split: split,
                   beforeMean: moved.beforeMean, nowMean: moved.nowMean, change: share,
                   verdict: verdict(change: share, higherIsBetter: measure.higherIsBetter))
    }

    /// A measure over the `span` days ending on `today` against the `span` days before them, or nil when either is
    /// too thin. The summary's rows read it, and so does every other place that says how a measure moved over a span
    /// (Android's trend tiles through the core), so none of them can split or gate the days differently.
    public static func change(series: [(day: String, value: Double)], span: Int, today: String) -> TrendWindowChange? {
        guard span > 0, let cutKey = dayKey(today, minus: span),
              let startKey = dayKey(today, minus: 2 * span) else { return nil }
        // Through `TrendWindow`, so this verdict and the chip beside the measure's own chart cannot answer
        // the same question differently. It owns the split and the coverage rule.
        return TrendWindow.change(of: series.map { (key: $0.day, value: $0.value) }, after: startKey, cut: cutKey,
                                  minimumReadings: TrendWindow.minimumReadings(forSpan: span))
    }

    /// Steady inside the deadband, otherwise better or worse by the measure's good direction.
    public static func verdict(change: Double, higherIsBetter: Bool?) -> Verdict {
        if abs(change) < deadband { return .steady }
        guard let up = higherIsBetter else { return .neutral }
        return (change > 0) == up ? .better : .worse
    }

    /// `key` moved back by whole calendar days. Day keys are dates without a zone, so the arithmetic runs in
    /// UTC, where every day has 24 hours; the local calendar's answer is the same key.
    public static func dayKey(_ key: String, minus days: Int) -> String? {
        guard let date = dayFormatter.date(from: key) else { return nil }
        return dayFormatter.string(from: date.addingTimeInterval(-Double(days) * 86_400))
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
