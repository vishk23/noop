import Foundation

/// Per-user affine PAT -> systolic blood-pressure calibration (research twin of
/// `Tools/PatPressure/patbp.py`'s `PatModel` / `estimate`).
///
/// NOT a medical measurement, a shipped estimator or a diagnostic classifier. It mirrors the
/// `PpgHr` discipline: it computes a candidate value and REFUSES (never fabricates) when it cannot
/// vouch for it — too few calibration pairs, a calibration range too flat to mean anything (the
/// #194 trap), a stale calibration, or a live PAT outside the calibrated range.
///
/// Pulse ARRIVAL time, not isolated vascular transit time: it folds in the pre-ejection period,
/// which a single wrist sensor cannot separate. Any production use is MG-gated
/// (`Whoop5Variant.isMG`), default-off, Experimental, non-diagnostic, stored beside the incumbent,
/// and never wired to a downstream gate (recovery / strain / illness).
///
/// Pure + Foundation-only so it is unit-testable with no app, no strap, no CoreBluetooth. Keep the
/// formula (feature, OLS, confidence, rounding) byte-identical to the Python twin; the oracle in
/// `main.swift` carries expected values generated from it.
public struct PatModel: Equatable, Sendable {
    public let a: Double
    public let b: Double
    public let rmse: Double
    public let n: Int
    public let patMin: Double
    public let patMax: Double
    public let bpSpan: Double
    public let lastCalibUnix: Int
}

public enum PatPressure {
    /// Regression feature: 1000/PAT. Blood pressure rises as the wave speeds up (PAT shortens), so
    /// the inverse is the near-linear feature. Caller guarantees `patMs > 0`.
    public static func feature(_ patMs: Double) -> Double { 1000.0 / patMs }

    /// Ordinary least squares y = a + b*x. nil on a degenerate (constant-x) design — the "BP never
    /// moved" case the caller must be told about, not handed a slope for.
    static func ols(_ xs: [Double], _ ys: [Double]) -> (a: Double, b: Double, rmse: Double)? {
        let n = xs.count
        guard n >= 2 else { return nil }
        let nD = Double(n)
        let mx = xs.reduce(0, +) / nD
        let my = ys.reduce(0, +) / nD
        var sxx = 0.0, sxy = 0.0
        for (x, y) in zip(xs, ys) { sxx += (x - mx) * (x - mx); sxy += (x - mx) * (y - my) }
        guard sxx != 0 else { return nil }
        let b = sxy / sxx
        let a = my - b * mx
        var ss = 0.0
        for (x, y) in zip(xs, ys) { let r = y - (a + b * x); ss += r * r }
        return (a, b, (ss / nD).squareRoot())
    }

    public static func fit(patMs: [Double], systolic: [Double], lastCalibUnix: Int) -> PatModel? {
        guard patMs.count == systolic.count, !patMs.isEmpty else { return nil }
        let xs = patMs.map(feature)
        guard let f = ols(xs, systolic),
              let lo = patMs.min(), let hi = patMs.max(),
              let sLo = systolic.min(), let sHi = systolic.max() else { return nil }
        return PatModel(a: f.a, b: f.b, rmse: f.rmse, n: patMs.count,
                        patMin: lo, patMax: hi, bpSpan: sHi - sLo, lastCalibUnix: lastCalibUnix)
    }

    public enum Estimate: Equatable, Sendable {
        case ok(systolic: Int, confidence: Double)
        case refused(reason: String)
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v < lo ? lo : (v > hi ? hi : v)
    }

    /// Single-shot systolic estimate, or a refusal naming why none can be vouched for.
    ///
    /// `confidence` is a heuristic quality index in [0,1] (calibration size, BP span, in-sample
    /// residual, distance from the calibrated PAT range). It is NOT a probability and NOT an error
    /// bound, and must never be displayed as either. The 7-day `maxAgeSeconds` default is a
    /// placeholder until a drift table from real captures supports a window.
    public static func estimate(_ m: PatModel, patMs: Double, nowUnix: Int,
                                minPairs: Int = 4, minSpan: Double = 15.0,
                                maxAgeSeconds: Int = 7 * 86_400) -> Estimate {
        if m.n < minPairs { return .refused(reason: "too_few_calibration_pairs") }
        if m.bpSpan < minSpan { return .refused(reason: "calibration_range_too_narrow") }
        if patMs < m.patMin * 0.9 || patMs > m.patMax * 1.1 {
            return .refused(reason: "pat_out_of_calibrated_range")
        }
        if nowUnix - m.lastCalibUnix > maxAgeSeconds { return .refused(reason: "calibration_stale") }
        let x = feature(patMs)
        let sbp = m.a + m.b * x
        let rangeFactor: Double
        if patMs < m.patMin {
            rangeFactor = clamp(1.0 - (m.patMin - patMs) / (m.patMin * 0.1), 0.0, 1.0)
        } else if patMs > m.patMax {
            rangeFactor = clamp(1.0 - (patMs - m.patMax) / (m.patMax * 0.1), 0.0, 1.0)
        } else {
            rangeFactor = 1.0
        }
        let spanFactor = clamp(m.bpSpan / 40.0, 0.0, 1.0)
        let nFactor = clamp(Double(m.n) / 12.0, 0.0, 1.0)
        let fitFactor = clamp(1.0 - m.rmse / 10.0, 0.0, 1.0)
        let conf = spanFactor * nFactor * rangeFactor * fitFactor
        // Round half away from zero (values are non-negative), matching the Python twin's oracle.
        return .ok(systolic: Int(sbp.rounded()), confidence: (conf * 1000).rounded() / 1000)
    }
}
