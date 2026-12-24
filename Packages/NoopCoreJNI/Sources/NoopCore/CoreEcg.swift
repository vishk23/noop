import Foundation
import StrandAnalytics
import StrandCore
import WhoopProtocol
import WhoopStore

/// Saved WHOOP MG ECG readings on Android (parity plan 2.3), after Apple's `EcgReadingListView` and
/// `EcgReadingDetailView`: the list, one reading's sample strip with the strap's result, and the measurements
/// `EcgAnalysis` takes from the strip on display (nothing is stored). Recording is `CoreEcgCapture`.
enum CoreEcg {
    /// One sample every 10 ms (`EcgPaper.sampleRate`).
    static let sampleRate = 100

    struct Row: Encodable {
        var id: String, startTs: Int, category: String, title: String, tone: String
        var averageHr: Int?, variability: Int?, seconds: Int
        var wrist: String, resultCode: Int, quality: Int?, missingSegments: Int, interruptions: Int, status: String
        var unreadable: [String]
        /// A few seconds of the strip for the list's small line.
        var excerpt: [Int]
    }
    struct Detail: Encodable {
        var reading: Row
        /// The strip as it is drawn (`EcgReadingStrip.centered`), lost stretches as gaps (null).
        var trace: [Int?]
        var analysis: Analysis?
    }
    struct Analysis: Encodable {
        var meanHeartRate: Double, minHeartRate: Double, maxHeartRate: Double, irregularBeats: Int
        var rmssdMs: Double?, sdnnMs: Double?, pnn50: Double?
        var template: [Double], templateRIndex: Int, beatsAveraged: Int, beatsDetected: Int
        var pOnsetMs: Double?, qrsOnsetMs: Double?, jPointMs: Double?, tEndMs: Double?
        var prMs: Double?, qrsMs: Double?, qtMs: Double?, qtcFridericiaMs: Double?
        /// Beats in samples from the start of the strip, for the marks on it.
        var beats: [Double]
        var intervals: [Interval]
        var intervalLowMs: Double, intervalHighMs: Double
    }
    struct Interval: Encodable {
        var seconds: Double, ms: Double, irregular: Bool
    }
    struct Comparison: Encodable {
        var first: Detail, second: Detail
        var rows: [ComparisonRow]
    }
    struct ComparisonRow: Encodable {
        var measure: String, first: Int?, second: Int?, difference: Int?
    }

    static func run(_ op: String, args: [String: Any], store: WhoopStore) async -> String {
        let id = args["id"] as? String ?? ""
        switch op {
        case "ecg.capture":
            return await CoreEcgCapture.shared.handle(args, store: store)
        case "ecg.readings":
            // `endingFrom` (unix seconds): only the readings that ended at or after it, for Today's timeline.
            return await list(store, endingFrom: (args["endingFrom"] as? NSNumber)?.intValue)
        case "ecg.reading":
            guard let (detail, _) = await detail(id, store) else { return "null" }
            return CoreRead.json(detail)
        case "ecg.compare":
            guard let a = await detail(id, store), let b = await detail(args["other"] as? String ?? "", store) else { return "null" }
            let rows = EcgComparison.rows(a.1, b.1).map {
                ComparisonRow(measure: $0.measure.rawValue, first: $0.first, second: $0.second, difference: $0.difference)
            }
            return CoreRead.json(Comparison(first: a.0, second: b.0, rows: rows))
        case "ecg.delete":
            do { try await store.deleteEcgReading(id: id) } catch { return #"{"error":"deleteFailed"}"# }
            return await list(store)
        default:
            return #"{"error":"unknownOp"}"#
        }
    }

    private static func list(_ store: WhoopStore, endingFrom: Int? = nil) async -> String {
        let read: [EcgReadingRow]?
        if let endingFrom { read = try? await store.ecgReadings(endingFrom: endingFrom) } else { read = try? await store.ecgReadings() }
        guard let readings = read else { return #"{"error":"storeUnavailable"}"# }
        var rows: [Row] = []
        for reading in readings {
            let samples = EcgReadingStrip.flatten((try? await store.ecgReadingPackets(id: reading.id)) ?? [])
            rows.append(row(reading, excerpt: EcgReadingStrip.excerpt(samples).map { Int($0) }))
        }
        return CoreRead.json(["readings": rows])
    }

    private static func detail(_ id: String, _ store: WhoopStore) async -> (Detail, EcgAnalysis.Result?)? {
        guard let reading = try? await store.ecgReadings().first(where: { $0.id == id }) else { return nil }
        let samples = EcgReadingStrip.flatten((try? await store.ecgReadingPackets(id: id)) ?? [])
        let result = samples.isEmpty ? nil : EcgAnalysis.analyze(samples, compensatingHighPassHz: EcgAnalysis.strapHighPassHz)
        let trace = EcgReadingStrip.centered(samples).map { $0.map { Int($0.rounded()) } }
        return (Detail(reading: row(reading, excerpt: []), trace: trace, analysis: result.map(analysis)), result)
    }

    /// `EcgMeasurementsSection`: the strap's high-pass undone, then rhythm, HRV and the average beat's intervals.
    static func analysis(_ a: EcgAnalysis.Result) -> Analysis {
        return Analysis(meanHeartRate: a.meanHeartRate, minHeartRate: a.minHeartRate, maxHeartRate: a.maxHeartRate,
                        irregularBeats: a.irregularBeats, rmssdMs: a.rmssdMs, sdnnMs: a.sdnnMs, pnn50: a.pnn50,
                        template: a.template, templateRIndex: a.templateRIndex, beatsAveraged: a.beatsAveraged,
                        beatsDetected: a.beatsDetected, pOnsetMs: a.fiducials?.pOnsetMs, qrsOnsetMs: a.fiducials?.qrsOnsetMs,
                        jPointMs: a.fiducials?.jPointMs, tEndMs: a.fiducials?.tEndMs, prMs: a.prMs, qrsMs: a.qrsMs,
                        qtMs: a.qtMs, qtcFridericiaMs: a.qtcFridericiaMs, beats: a.beatPositions,
                        intervals: a.intervals.map { Interval(seconds: $0.seconds, ms: $0.ms, irregular: $0.irregular) },
                        intervalLowMs: a.intervalSpanMs.lowerBound, intervalHighMs: a.intervalSpanMs.upperBound)
    }

    static func row(_ r: EcgReadingRow, excerpt: [Int]) -> Row {
        Row(id: r.id, startTs: r.startTs, category: r.category, title: title(r.category), tone: tone(r.category),
            averageHr: r.averageHr, variability: r.variabilityRaw, seconds: r.sampleCount / sampleRate, wrist: r.wrist,
            resultCode: r.resultCode, quality: r.quality, missingSegments: r.missingSegments,
            interruptions: r.interruptions, status: r.status, unreadable: unreadable(UInt8(clamping: r.unreadableMask)),
            excerpt: excerpt)
    }

    /// `EcgCategoryText.title`.
    static func title(_ raw: String) -> String {
        switch EcgCategory(rawValue: raw) {
        case .sinusRhythm: return String(localized: "Sinus rhythm")
        case .lowHeartRate: return String(localized: "Low heart rate")
        case .possibleAfib: return String(localized: "Signs of atrial fibrillation")
        case .afibHighHeartRate: return String(localized: "Signs of atrial fibrillation, high heart rate")
        case .highHeartRate: return String(localized: "High heart rate")
        case .highHeartRateNoAfib: return String(localized: "High heart rate, no signs of atrial fibrillation")
        case .inconclusive: return String(localized: "Inconclusive")
        case .unreadable, .none: return String(localized: "Unreadable")
        }
    }

    /// `EcgCategoryText.tint` as a tone the Android palette resolves.
    static func tone(_ raw: String) -> String {
        switch EcgCategory(rawValue: raw) {
        case .sinusRhythm: return "positive"
        case .possibleAfib, .afibHighHeartRate: return "critical"
        case .lowHeartRate, .highHeartRate, .highHeartRateNoAfib: return "warning"
        default: return "neutral"
        }
    }

    /// `EcgCategoryText.unreadableReasons`.
    static func unreadable(_ mask: UInt8) -> [String] {
        let m = EcgUnreadableMask(raw: mask)
        var out: [String] = []
        if m.lowAmplitude { out.append(String(localized: "The signal was too weak.")) }
        if m.significantNoise { out.append(String(localized: "There was too much noise.")) }
        if m.unstableSignal { out.append(String(localized: "The signal was unstable.")) }
        if m.notEnoughData { out.append(String(localized: "There was not enough data.")) }
        return out
    }
}
