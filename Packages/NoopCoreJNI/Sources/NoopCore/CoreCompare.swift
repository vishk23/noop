import Foundation
import StrandAnalytics

// Analysis migration required: no. Presentation of the series the screen already holds through `CompareReading`.

/// The Compare screen on Android (iOS `CompareView`): where each line breaks at a gap, how many days the measures
/// share, the pairs read with the chosen day shift as one family under the app's significance rule, and every
/// sentence the screen shows about them.
enum CoreCompare {
    struct Pair: Encodable {
        let a: Int
        let b: Int
        let n: Int
        let r: Double?
        /// "clear", "unclear" or "tooFew".
        let verdict: String
        let caption: String
        let sentence: String
        /// The paired days as `[a, b]`, one dot each on the scatter (iOS `ForgePairScatter`), and whether its fit
        /// line is drawn (`CompareReading.Reading.showsFitLine`: only through a clear relation).
        var points: [[Double]] = []
        var showsFitLine: Bool = false
        /// The least-squares line through the dots as `[aLow, bAtLow, aHigh, bAtHigh]`, only where it is drawn, so
        /// Android draws the line and computes nothing (iOS `ForgePairScatter`).
        var fit: [Double]? = nil
    }
    /// The least-squares line through `points` from the lowest to the highest `a`, as the iPhone's scatter draws it;
    /// nil when the points have no spread along `a`.
    static func fitLine(_ points: [(Double, Double)]) -> [Double]? {
        guard points.count >= 2, let loA = points.map(\.0).min(), let hiA = points.map(\.0).max(), hiA > loA else { return nil }
        let n = Double(points.count)
        let meanA = points.reduce(0) { $0 + $1.0 } / n
        let meanB = points.reduce(0) { $0 + $1.1 } / n
        let spread = points.reduce(0) { $0 + ($1.0 - meanA) * ($1.0 - meanA) }
        guard spread > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.0 - meanA) * ($1.1 - meanB) } / spread
        return [loA, meanB + slope * (loA - meanA), hiA, meanB + slope * (hiA - meanA)]
    }

    struct Output: Encodable {
        /// Per series, the unbroken stretch of each row (`CompareReading.runs`).
        let runs: [[Int]]
        let shared: String?
        let gapNote: String?
        let overlaySummary: String
        let shiftTitle: String
        let shiftLabels: [String]
        let shiftAccessibility: String
        /// Whether the screen offers the shift (two measures with readings).
        let offersShift: Bool
        let empty: String
        let pairs: [Pair]
    }

    static func run(_ args: [String: Any]) -> Output {
        let raw = args["series"] as? [[String: Any]] ?? []
        let titles = raw.map { $0["title"] as? String ?? "" }
        let rows: [[(day: String, value: Double)]] = raw.map { s in
            (s["rows"] as? [[Any]] ?? []).compactMap { r in
                guard r.count >= 2, let day = r[0] as? String, let v = (r[1] as? NSNumber)?.doubleValue else { return nil }
                return (day: day, value: v)
            }
        }
        let shift = CompareReading.Shift(rawValue: (args["shift"] as? NSNumber)?.intValue ?? 0) ?? .sameDay
        let phrase = args["phrase"] as? String ?? ""
        return output(titles: titles, rows: rows, shift: shift, phrase: phrase)
    }

    static func output(titles: [String], rows: [[(day: String, value: Double)]], shift: CompareReading.Shift,
                       phrase: String) -> Output {
        let runs = rows.map { CompareReading.runs(days: $0.map(\.day)) }
        let nonEmpty = rows.indices.filter { !rows[$0].isEmpty }
        let shared = sharedLine(nonEmpty.map { rows[$0].map(\.day) })
        // Joined plainly: list formatting is not in every Foundation the core is built against.
        let names = nonEmpty.map { titles[$0] }.joined(separator: ", ")
        let summary = shared.map { String(localized: "Overlay of \(names), \($0)") } ?? String(localized: "Overlay of \(names)")

        var found: [(a: Int, b: Int, days: [CompareReading.PairedDay])] = []
        for (x, i) in nonEmpty.enumerated() {
            for j in nonEmpty.dropFirst(x + 1) {
                let days = CompareReading.paired(rows[i], rows[j], shiftDays: shift.rawValue)
                if !days.isEmpty { found.append((i, j, days)) }
            }
        }
        let readings = CompareReading.read(family: found.map(\.days))
        var pairs = zip(found, readings).map { f, reading in
            Pair(a: f.a, b: f.b, n: reading.n, r: reading.correlation?.r, verdict: reading.verdict.rawValue,
                 caption: caption(titles[f.a], titles[f.b], n: reading.n, shift: shift),
                 sentence: sentence(titles[f.a], titles[f.b], r: reading.correlation?.r ?? 0, verdict: reading.verdict),
                 points: f.days.map { [$0.a, $0.b] }, showsFitLine: reading.showsFitLine,
                 fit: reading.showsFitLine ? fitLine(f.days.map { ($0.a, $0.b) }) : nil)
        }
        // Clear relationships first, then the strongest; pairs with too few days last (iOS `pairResults`).
        pairs.sort { l, r in
            let lf = l.verdict == "tooFew", rf = r.verdict == "tooFew"
            if lf != rf { return rf }
            let lc = l.verdict == "clear", rc = r.verdict == "clear"
            if lc != rc { return lc }
            return abs(l.r ?? 0) > abs(r.r ?? 0)
        }
        return Output(
            runs: runs, shared: shared,
            gapNote: nonEmpty.contains { (runs[$0].last ?? 0) > 0 }
                ? String(localized: "Lines break where three or more days have no reading.") : nil,
            overlaySummary: summary,
            shiftTitle: String(localized: "Read the second measure"),
            shiftLabels: [String(localized: "Same day"), String(localized: "+1 day"), String(localized: "+2 days")],
            shiftAccessibility: String(localized: "Day shift between the two measures"),
            offersShift: nonEmpty.count >= 2,
            empty: shift == .sameDay
                ? String(localized: "Not enough overlapping days between these metrics in \(phrase). Widen the range.")
                : String(localized: "No days line up with this shift in \(phrase). Try the same day or widen the range."),
            pairs: pairs)
    }

    /// `CompareView.sharedDaysLine`: nil with fewer than two measures.
    static func sharedLine(_ series: [[String]]) -> String? {
        guard series.count >= 2 else { return nil }
        let n = CompareReading.sharedDayCount(series)
        if series.count == 2 {
            return n == 1 ? String(localized: "1 day with both values") : String(localized: "\(n) days with both values")
        }
        return n == 1 ? String(localized: "1 day with all values") : String(localized: "\(n) days with all values")
    }

    /// `CompareView.pairCaption`: which measure is read when, and on how many days the two meet.
    static func caption(_ a: String, _ b: String, n: Int, shift: CompareReading.Shift) -> String {
        switch shift {
        case .sameDay:
            return n == 1 ? String(localized: "\(a), \(b) · 1 day together") : String(localized: "\(a), \(b) · \(n) days together")
        case .oneDay:
            return n == 1 ? String(localized: "\(b) the day after \(a) · 1 day together")
                : String(localized: "\(b) the day after \(a) · \(n) days together")
        case .twoDays:
            return n == 1 ? String(localized: "\(b) two days after \(a) · 1 day together")
                : String(localized: "\(b) two days after \(a) · \(n) days together")
        }
    }

    /// `CompareView.forgeSentence`.
    static func sentence(_ a: String, _ b: String, r: Double, verdict: CompareReading.Verdict) -> String {
        switch verdict {
        case .tooFew: return String(localized: "Too few days together to draw a line.")
        case .unclear: return String(localized: "No clear relation in these days.")
        case .clear: break
        }
        switch (abs(r), r >= 0) {
        case (..<0.5, true): return String(localized: "When \(a) rises, \(b) tends to rise a little. A link, not proof of cause.")
        case (..<0.5, false): return String(localized: "When \(a) rises, \(b) tends to fall a little. A link, not proof of cause.")
        case (_, true): return String(localized: "When \(a) rises, \(b) tends to rise. A clear link, not proof of cause.")
        case (_, false): return String(localized: "When \(a) rises, \(b) tends to fall. A clear link, not proof of cause.")
        }
    }
}
