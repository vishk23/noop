import Foundation
import StrandAnalytics
import StrandCore

/// Trends' "What changed" for Android (`trends.changeSummary`): the same rows, lead and headline the iPhone's
/// `TrendsChangeSummary` shows, read from the store the way `Repository.exploreSeries` reads them and compared
/// by the shared `WhatChanged`. Android sends only the span (and, optionally, today); every measure, its
/// series and its verdict are decided here, so the two phones cannot rank or name the measures differently.
public enum CoreTrendsChange {

    public struct Row: Encodable, Equatable {
        public let key: String
        public let source: String
        public let change: Double
        public let verdict: String
        public let split: Int
        public let beforeMean: Double
        public let nowMean: Double
        /// The measure's name, its two means worded with the catalog's precision and unit, and how many readings the
        /// recent span holds, as the iPhone's "Other measures" rows print them (`TrendsChangeSummary.row`).
        public var title: String = ""
        public var before: String = ""
        public var now: String = ""
        public var readingsLine: String = ""
    }

    public struct Summary: Encodable, Equatable {
        public let span: Int
        public let rows: [Row]
        /// The measure the headline names, by key; nil when nothing moved either way.
        public let lead: String?
        public let leadIndex: Int?
        /// "strong", "tougher", "mixed" or "steady".
        public let headline: String
        public let better: Int
        public let worse: Int
        public let steady: Int
    }

    /// The summary over `span` days against the span before, ending on `today` (the local day key, read from
    /// the clock when nil). A measure the app's catalog does not list is left out, as on the iPhone.
    public static func summary(reader: StoreReader, span: Int, today: String? = nil,
                               suppressedSleepWakeDays: Set<String> = []) async -> Summary {
        let span = max(1, span)
        let now = Date()
        let today = today ?? StoreReader.localDayKey(now)
        // `Repository.exploreSeries(days:)`'s window: back the read days from now, through tomorrow.
        let from = StoreReader.localDayKey(now.addingTimeInterval(-Double(WhatChanged.readDays(forSpan: span)) * 86_400))
        let to = StoreReader.localDayKey(now.addingTimeInterval(86_400))
        let lower = min(from, WhatChanged.dayKey(today, minus: WhatChanged.readDays(forSpan: span)) ?? from)
        let upper = max(to, today)
        let dailyRows = await CoreRead.dailyRows(from: lower, to: upper, reader: reader)
        var series: [String: [(day: String, value: Double)]] = [:]
        for m in WhatChanged.measures where MetricCatalog.metric(key: m.key, source: m.source) != nil {
            series[m.key] = await reader.exploreSeries(key: m.key, source: m.source, from: lower, to: upper,
                                                       dailyRows: dailyRows,
                                                       suppressedSleepWakeDays: suppressedSleepWakeDays)
        }
        return wire(WhatChanged.summarize(series: series, span: span, today: today), span: span)
    }

    static func wire(_ s: WhatChanged.Summary, span: Int) -> Summary {
        Summary(span: span,
                rows: s.rows.map { core in
                    var row = Row(key: core.key, source: core.source, change: core.change, verdict: core.verdict.rawValue,
                                  split: core.split, beforeMean: core.beforeMean, nowMean: core.nowMean)
                    if let metric = MetricCatalog.metric(key: core.key, source: core.source) {
                        row.title = metric.title
                        row.before = format(core.beforeMean, metric)
                        row.now = format(core.nowMean, metric)
                    }
                    row.readingsLine = DataBasisWording.line(DataBasis.count(readings: core.values.count - core.split), key: core.key)
                    return row
                },
                lead: s.lead?.key, leadIndex: s.leadIndex, headline: s.headline.rawValue,
                better: s.better, worse: s.worse, steady: s.steady)
    }

    /// Minutes as hours and minutes, everything else with the catalog's precision and unit (`TrendsChangeSummary.format`).
    static func format(_ value: Double, _ metric: MetricDescriptor) -> String {
        if metric.unit == "min" {
            let total = Int(value.rounded())
            return "\(total / 60):\(String(format: "%02d", total % 60)) h"
        }
        let decimals = metric.unit == "/100" ? 0 : metric.decimals
        let number = value.formatted(.number.precision(.fractionLength(decimals)).locale(AppLanguage.activeLocale))
        switch metric.unit {
        case "", "/100", "/3", "/5": return number
        default: return "\(number) \(metric.unit)"
        }
    }
}
