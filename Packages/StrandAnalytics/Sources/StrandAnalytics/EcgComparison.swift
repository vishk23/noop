import Foundation

/// Two measured ECG strips side by side, the same rows on every platform.
public enum EcgComparison {
    public enum Measure: String, Sendable, CaseIterable {
        case heartRate, pr, qrs, qt, qtc, rWave, rmssd
    }

    public struct Row: Equatable, Sendable {
        public let measure: Measure
        public let first: Int?
        public let second: Int?
        /// First minus second, from the rounded values shown beside it, so the row adds up.
        public var difference: Int? {
            guard let first, let second else { return nil }
            return first - second
        }
    }

    public static func rows(_ a: EcgAnalysis.Result?, _ b: EcgAnalysis.Result?) -> [Row] {
        Measure.allCases.map { Row(measure: $0, first: value($0, a), second: value($0, b)) }
    }

    private static func value(_ measure: Measure, _ r: EcgAnalysis.Result?) -> Int? {
        guard let r else { return nil }
        let value: Double?
        switch measure {
        case .heartRate: value = r.meanHeartRate
        case .pr: value = r.prMs
        case .qrs: value = r.qrsMs
        case .qt: value = r.qtMs
        case .qtc: value = r.qtcFridericiaMs
        case .rmssd: value = r.rmssdMs
        // A magnitude: its sign depends on how the lead is worn.
        case .rWave: value = r.template.indices.contains(r.templateRIndex) ? abs(r.template[r.templateRIndex]) : nil
        }
        return value.map { Int($0.rounded()) }
    }
}
