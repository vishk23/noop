import Foundation
import StrandAnalytics
import StrandCore

// Analysis migration required: no. Presentation: how many stored days stand behind a measure (`DataBasis`), worded
// by the iPhone's own `DataBasisWording`.

/// The quiet line under a measure on Android's Trends and explorer pages: "42 nights behind this", "Measured in
/// 18 of 26 weeks", or what is missing when nothing is stored. The host passes the day keys it already holds.
enum CoreDataBasis {
    struct Line: Encodable {
        /// The basis line, nil when the measure holds nothing in the window.
        let line: String?
        /// The basis with nothing stored ("No nights yet", "Nothing measured yet").
        let emptyLine: String
        /// The empty state of a measure with nothing stored at all.
        let emptyState: String
        /// "Nothing in the last 13 weeks", only for an item that named its window in weeks.
        let nothingRecent: String?
    }
    struct Output: Encodable {
        let items: [String: Line]
        /// The one line under both heart tiles, when the host asked for it.
        let heart: String?
    }

    static func run(_ args: [String: Any]) -> Output {
        let today = args["today"] as? String ?? StoreReader.localDayKey(Date())
        let firstWeekday = (args["firstWeekday"] as? NSNumber)?.intValue ?? 2
        var bases: [String: DataBasis] = [:]
        var keys: [String: String] = [:]
        var out: [String: Line] = [:]
        for raw in args["items"] as? [[String: Any]] ?? [] {
            guard let id = raw["id"] as? String, let key = raw["key"] as? String else { continue }
            let weeks = (raw["weeks"] as? NSNumber)?.intValue
            let basis: DataBasis
            if let readings = (raw["readings"] as? NSNumber)?.intValue {
                basis = DataBasis.count(readings: readings)
            } else {
                let window = weeks.map { $0 * 7 } ?? (raw["windowDays"] as? NSNumber)?.intValue
                basis = DataBasis.count(dayKeys: raw["dayKeys"] as? [String] ?? [], today: today, windowDays: window,
                                        firstWeekday: firstWeekday)
            }
            bases[id] = basis; keys[id] = key
            out[id] = Line(line: basis.phrase == .nothingYet ? nil : DataBasisWording.line(basis, key: key),
                           emptyLine: DataBasisWording.line(.empty, key: key),
                           emptyState: DataBasisWording.emptyState(key: key),
                           nothingRecent: weeks.map { String(localized: "Nothing in the last \($0) weeks") })
        }
        return Output(items: out, heart: heartLine(hrv: out["hrv"]?.line, rhr: out["rhr"]?.line))
    }

    /// `ForgeTrendsView.heartBasisLine`: said once when both rest on the same basis, else per measure.
    static func heartLine(hrv: String?, rhr: String?) -> String? {
        guard hrv != nil || rhr != nil else { return nil }
        if let h = hrv, h == rhr { return String(localized: "Both: \(h)") }
        var parts: [String] = []
        if let h = hrv { parts.append(String(localized: "HRV: \(h)")) }
        if let r = rhr { parts.append(String(localized: "Resting heart rate: \(r)")) }
        return parts.joined(separator: " · ")
    }
}
