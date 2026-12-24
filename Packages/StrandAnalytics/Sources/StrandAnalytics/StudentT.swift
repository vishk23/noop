import Foundation

/// Student's t distribution: the two-sided p-value of a t statistic.
///
/// The with/without comparisons and the journal's fits used to read their p-value off the normal curve. That is right
/// for many days and too sure of itself for few: five days against five at t = 2.306 came out at p 0.021, where
/// Student's t with 8 degrees of freedom says 0.05. On a journal that is exactly where a first tendency is decided.
enum StudentT {

    /// Two-sided p for `t` with `df` degrees of freedom. Beyond 100 000 degrees the normal curve, which it equals there.
    static func twoSidedP(t: Double, df: Double) -> Double {
        if t.isNaN || df.isNaN { return 1 }
        if t.isInfinite { return 0 }
        guard df > 0 else { return 1 }
        guard df < 100_000 else { return 2 * (1 - CorrelationEngine.normalCDF(abs(t))) }
        let p = regularizedIncompleteBeta(df / (df + t * t), a: df / 2, b: 0.5)
        return min(1, max(0, p))
    }

    /// I_x(a, b) by its continued fraction (Numerical Recipes 6.4), turned round where that converges faster.
    static func regularizedIncompleteBeta(_ x: Double, a: Double, b: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // Typed steps, summed in the same left-to-right order as one expression: Xcode 26.6 gave up type-checking
        // the single line in reasonable time.
        var logFront: Double = lgamma(a + b) - lgamma(a) - lgamma(b)
        logFront += a * log(x)
        logFront += b * log(1 - x)
        let front = exp(logFront)
        if x < (a + 1) / (a + b + 2) { return front * continuedFraction(x, a: a, b: b) / a }
        return 1 - front * continuedFraction(1 - x, a: b, b: a) / b
    }

    /// Lentz's evaluation of the incomplete beta's continued fraction.
    private static func continuedFraction(_ x: Double, a: Double, b: Double) -> Double {
        let tiny = 1e-300
        func guarded(_ v: Double) -> Double { abs(v) < tiny ? tiny : v }
        var c = 1.0
        var d = 1 / guarded(1 - (a + b) * x / (a + 1))
        var h = d
        for step in 1...2_000 {
            let m = Double(step), m2 = 2 * m
            let even = m * (b - m) * x / ((a - 1 + m2) * (a + m2))
            d = 1 / guarded(1 + even * d)
            c = guarded(1 + even / c)
            h *= d * c
            let odd = -(a + m) * (a + b + m) * x / ((a + m2) * (a + 1 + m2))
            d = 1 / guarded(1 + odd * d)
            c = guarded(1 + odd / c)
            let delta = d * c
            h *= delta
            if abs(delta - 1) < 1e-14 { break }
        }
        return h
    }
}
