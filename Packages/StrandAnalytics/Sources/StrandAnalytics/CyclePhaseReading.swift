import Foundation
import WhoopStore

// CyclePhaseReading.swift — the cycle phase from the stored nights, one computation for both phones. Each night's
// skin-temperature deviation, resting heart rate and HRV is z-scored against the personal baseline, and
// `CyclePhaseEngine.classify` reads the run with the logged period starts. It was the app target's
// `CyclePhaseReading` (`Strand/Data/CycleReading.swift`); it moved into the core with the "three over six" shift rule
// (`CycleShiftRule`, decision 2026-12-10) so the nights that rule reads are fused in one place.
public enum CyclePhaseReading {
    public struct Output: Sendable {
        public let result: CyclePhaseEngine.Result
        /// The fused nightly index, oldest first, for the history chart.
        public let curve: [Double]

        public init(result: CyclePhaseEngine.Result, curve: [Double]) {
            self.result = result
            self.curve = curve
        }
    }

    public static func classify(days: [DailyMetric], loggedPeriodStarts: [String]) -> Output? {
        // The deviation's own bounds: the absolute skin_temp cfg (20 to 42 °C) rejected every night, so the baseline
        // never became usable and the engine stayed on "learning" for everyone.
        let tempCfg = Baselines.skinTempDeviationCfg
        guard let rhrCfg = Baselines.metricCfg["resting_hr"], let hrvCfg = Baselines.metricCfg["hrv"] else { return nil }
        // The nightly deviation is z-scored against its own folded spread, a zero-centred personal baseline; RHR and
        // HRV z-score their raw columns. Oldest to newest.
        let sorted = days.sorted { $0.day < $1.day }
        let skinState = Baselines.foldHistory(sorted.map { $0.skinTempDevC }, cfg: tempCfg)
        let rhrState = Baselines.foldHistory(sorted.map { $0.restingHr.map(Double.init) }, cfg: rhrCfg)
        let hrvState = Baselines.foldHistory(sorted.map { $0.avgHrv }, cfg: hrvCfg)
        var nights: [CyclePhaseEngine.Night] = []
        var curve: [Double] = []
        for d in sorted {
            let tempZ = d.skinTempDevC.map { skinState.usable ? Baselines.deviation($0, state: skinState).z : $0 / 0.3 }
            let rhrZ = rhrState.usable ? d.restingHr.map { Baselines.deviation(Double($0), state: rhrState).z } : nil
            let hrvZ = hrvState.usable ? d.avgHrv.map { Baselines.deviation($0, state: hrvState).z } : nil
            nights.append(CyclePhaseEngine.Night(day: d.day, tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ))
            if let fused = CyclePhaseEngine.fusedIndex(tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ) { curve.append(fused) }
        }
        // The pure engine cross-validates the logged starts against the temperature shift rather than trusting a
        // mistimed log blindly.
        return Output(result: CyclePhaseEngine.classify(nights, baselineUsable: skinState.usable,
                                                         loggedPeriodStarts: loggedPeriodStarts),
                      curve: curve)
    }
}
