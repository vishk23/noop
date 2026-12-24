import Foundation
import StrandAnalytics

/// Android's door to the one correlation and the one significance rule (Training Load plan Q53, Q76): every
/// "how closely do these move together, and is it clear?" is answered here, for the comparison, Insights, the Mind
/// section and the lab book alike, so no Pearson or threshold of its own is left in Kotlin.
enum CoreStats {
    struct Item: Encodable {
        var r: Double
        var n: Int
        var p: Double
        /// Clear under `SignificanceRule`, the request's items forming one family.
        var clear: Bool
    }

    /// `stats.correlate`: `items` is one family; each item is either two day series (`a`, `b` as
    /// [["yyyy-MM-dd", value]], optional `lag` in days, b read that many days after a) or ready pairs (`xy` as
    /// [[x, y]]). Answers one entry per item, `null` where no correlation can be formed.
    static func correlate(_ args: [String: Any]) -> [Item?] {
        func series(_ raw: Any?) -> [(day: String, value: Double)] {
            (raw as? [[Any]] ?? []).compactMap { row in
                guard row.count == 2, let day = row[0] as? String, let v = (row[1] as? NSNumber)?.doubleValue else { return nil }
                return (day, v)
            }
        }
        let items = args["items"] as? [[String: Any]] ?? []
        let correlations: [Correlation?] = items.map { item in
            if let xy = item["xy"] as? [[NSNumber]] {
                return CorrelationEngine.pearson(xy.compactMap { $0.count == 2 ? ($0[0].doubleValue, $0[1].doubleValue) : nil })
            }
            let a = series(item["a"]), b = series(item["b"])
            let lag = (item["lag"] as? NSNumber)?.intValue ?? 0
            return lag == 0 ? CorrelationEngine.pearson(CorrelationEngine.alignByDay(a, b))
                            : CorrelationEngine.lagged(x: a, y: b, lagDays: lag)
        }
        let present = correlations.compactMap { $0 }
        let clear = SignificanceRule.clear(present)
        var k = 0
        return correlations.map { c in
            guard let c else { return nil }
            defer { k += 1 }
            return Item(r: c.r, n: c.n, p: c.pApprox, clear: clear[k])
        }
    }
}
