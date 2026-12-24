import Foundation
import WhoopStore

// IllnessSignalReading.swift — the illness heads-up from the day history, one computation for both phones (training
// plan phase 3, §9.3 Paket 6 as amended by Q70 and Q76). It was the iPhone's `AppModel.applyIllnessSignal` body and a
// separate Kotlin z-score; both now ask this.
//
// Each signal is z-scored illness-ward against the personal baseline folded over the nights before the last three
// (`Baselines`), smoothed over two nights but counted only while the newest night clears the same bar (#2533). The
// skin temperature is a stored deviation, z-scored against a 0.3 °C personal spread; an absolute °C in that column
// (`skinDeviation`) is no deviation and is left out. `IllnessSignalEngine` decides.
//
// Cycle context (Q70). In the second half of a cycle temperature and resting heart rate rise for reasons that have
// nothing to do with an infection. When the wearer's OWN rise is known from two or three earlier cycles, it is taken
// off before the engine reads them, and the result says so. Only the part of that rise the baseline does not
// already hold is taken off: the baseline month mixes both halves of the cycle, so a night in the second half sits
// only `offset × (1 − luteal share of the baseline nights)` above it. Never when:
//   - no cycle start is logged (the cycle day is unknown, so the phase is only the nights' guess);
//   - fewer than two earlier cycles show a measured rise (no history, no assumption);
//   - the cycle has run past its expected length (a late period is not explained by the cycle);
//   - the rise exceeds the wearer's own offset by more than a margin;
//   - HRV or respiration fire as well.
// There is no "fever" ceiling from skin temperature: a wrist reading is not a body temperature.

public enum IllnessSignalReading {

    /// What the signals measured, for the caller's own wording of the fired signals.
    public struct Deltas: Equatable, Sendable {
        /// Newest resting HR minus the baseline mean, bpm, when higher.
        public var restingHRUp: Int?
        /// HRV's drop below the baseline mean, percent, when lower.
        public var hrvDownPercent: Int?
        /// The newest skin-temperature deviation, °C, when above zero.
        public var skinTempUp: Double?
        /// Whether respiration is above the baseline mean.
        public var respirationUp: Bool
    }

    /// The signals before the engine decides.
    public struct Prepared: Equatable, Sendable {
        public var inputs: IllnessSignalEngine.Inputs
        /// Whether a resting-HR or HRV baseline is trusted enough to raise.
        public var baselineTrusted: Bool
        public var distanceFeatures: IllnessDistance.FeatureVector
        public var deltas: Deltas
    }

    /// The wearer's own second-half rise, from earlier cycles.
    public struct LutealOffset: Equatable, Sendable {
        public let skinTempC: Double
        public let restingHR: Double
        public let cycles: Int
        public init(skinTempC: Double, restingHR: Double, cycles: Int) {
            self.skinTempC = skinTempC; self.restingHR = restingHR; self.cycles = cycles
        }
    }

    /// Where today sits in the cycle, as the one resolved phase says (`CyclePhaseResolver`).
    public struct CycleState: Equatable, Sendable {
        public var inSecondHalf: Bool
        /// Today's cycle day from a logged start.
        public var cycleDay: Int?
        /// The wearer's usual cycle length (logged gaps or the engine's), nil when unknown.
        public var expectedLength: Int?
        public var offset: LutealOffset?
        /// The days known to lie in a second half ("yyyy-MM-dd"), from the cycles with a measured rise, so the
        /// share of them in the baseline month is known.
        public var lutealDays: Set<String>
        public init(inSecondHalf: Bool, cycleDay: Int?, expectedLength: Int?, offset: LutealOffset?,
                    lutealDays: Set<String> = []) {
            self.inSecondHalf = inSecondHalf; self.cycleDay = cycleDay
            self.expectedLength = expectedLength; self.offset = offset; self.lutealDays = lutealDays
        }
    }

    public struct Output: Equatable, Sendable {
        public let result: IllnessSignalEngine.Result
        public let prepared: Prepared
        public let distance: IllnessDistance.Result
        /// True when the wearer's own cycle rise was taken off and that lowered the level ("probably your cycle").
        public let cycleAdjusted: Bool
    }

    /// Earlier cycles needed before the offset is used.
    public static let minimumOffsetCycles = 2
    /// The most recent completed cycles the offset is learned from.
    public static let offsetCycles = 3
    /// ASSUMPTION (NOOP's own): how far above the wearer's own offset a rise may go and still be the cycle.
    public static let skinTempMarginC = 0.2
    public static let restingHRMargin = 3.0
    /// Days past the expected length after which a late period is no longer the cycle's doing.
    public static let expectedPeriodGraceDays = 2
    /// The personal spread a skin-temperature deviation is z-scored against.
    static let skinTempSpread = 0.3

    // MARK: - Prepare

    /// The night's skin-temperature deviation, nil when `skinTempDevC` holds an absolute wrist °C instead: that
    /// column is bimodal (Apple imports may write the absolute there, `DailyMetric.skinTempC`'s doc) and
    /// `VitalBands.isAbsoluteSkinTemp` separates the two by magnitude. Read as a deviation, 33 °C would be z ≈ 110.
    static func skinDeviation(_ day: DailyMetric) -> Double? {
        guard let value = day.skinTempDevC, !VitalBands.isAbsoluteSkinTemp(value) else { return nil }
        return value
    }

    /// The nights the baseline is folded over: about 28 ending three days before the newest.
    static func baselineNights(_ days: [DailyMetric]) -> [DailyMetric] { Array(days.suffix(31).dropLast(3)) }

    /// The illness-ward signals of the newest day in `days` (oldest first), with `skinTempOffset` (°C) and
    /// `restingHROffset` (bpm) taken off the recent nights first; zero offsets read them as they are.
    public static func prepare(_ days: [DailyMetric], skinTempOffset: Double = 0, restingHROffset: Double = 0) -> Prepared? {
        guard let latest = days.last else { return nil }
        let recent = Array(days.suffix(2))
        let base = baselineNights(days)
        func mean(_ vals: [Double]) -> Double? { vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count) }
        func rm(_ kp: (DailyMetric) -> Double?) -> Double? { mean(recent.compactMap(kp)) }

        func signal(_ kp: (DailyMetric) -> Double?, cfgKey: String, illnessUp: Bool, offset: Double = 0)
            -> (reading: IllnessSignalEngine.SignalReading, trusted: Bool)? {
            guard let cfg = Baselines.metricCfg[cfgKey], let recentMean = rm(kp),
                  let latestValue = kp(latest) else { return nil }
            let state = Baselines.foldHistory(base.map(kp), cfg: cfg)
            guard state.usable else { return (IllnessSignalEngine.SignalReading(zIllnessward: 0, present: false), false) }
            let dev = Baselines.deviation(recentMean - offset, state: state)
            let latestDev = Baselines.deviation(latestValue - offset, state: state)
            let z = illnessUp ? min(dev.z, latestDev.z) : min(-dev.z, -latestDev.z)
            return (IllnessSignalEngine.SignalReading(zIllnessward: z), state.trusted)
        }

        let rhr = signal({ $0.restingHr.map(Double.init) }, cfgKey: "resting_hr", illnessUp: true, offset: restingHROffset)
        let hrv = signal({ $0.avgHrv }, cfgKey: "hrv", illnessUp: false)
        let resp = signal({ $0.respRateBpm }, cfgKey: "resp", illnessUp: true)
        var skin: (reading: IllnessSignalEngine.SignalReading, trusted: Bool)?
        if let recentSkin = rm(skinDeviation), let latestSkin = skinDeviation(latest) {
            let z = (min(recentSkin, latestSkin) - skinTempOffset) / skinTempSpread
            skin = (IllnessSignalEngine.SignalReading(zIllnessward: z), true)
        }
        func zIfPresent(_ r: (reading: IllnessSignalEngine.SignalReading, trusted: Bool)?) -> Double? {
            guard let reading = r?.reading, reading.present else { return nil }
            return reading.zIllnessward
        }

        var deltas = Deltas(respirationUp: false)
        if let r = latest.restingHr.map(Double.init), let b = mean(base.compactMap { $0.restingHr.map(Double.init) }), r > b {
            deltas.restingHRUp = Int((r - b).rounded())
        }
        if let r = latest.avgHrv, let b = mean(base.compactMap { $0.avgHrv }), b > 0, r < b {
            deltas.hrvDownPercent = Int(((1 - r / b) * 100).rounded())
        }
        if let r = skinDeviation(latest), r > 0 { deltas.skinTempUp = r }
        if let r = latest.respRateBpm, let b = mean(base.compactMap { $0.respRateBpm }), r > b { deltas.respirationUp = true }

        return Prepared(
            inputs: IllnessSignalEngine.Inputs(restingHR: rhr?.reading, skinTemp: skin?.reading, hrv: hrv?.reading,
                                               respiration: resp?.reading),
            baselineTrusted: (rhr?.trusted ?? false) || (hrv?.trusted ?? false),
            distanceFeatures: IllnessDistance.FeatureVector(restingHR: zIfPresent(rhr), rmssd: zIfPresent(hrv),
                                                            skinTemp: zIfPresent(skin), respiration: zIfPresent(resp)),
            deltas: deltas)
    }

    // MARK: - Evaluate

    /// The heads-up for the newest day: the engine on the signals as they are, and, when the cycle may explain
    /// them (`CycleState`, the rules above), on the signals with the wearer's own second-half rise taken off.
    /// `context.baselineTrusted` is set from the signals; `labels` are the caller's words for the fired signals.
    public static func evaluate(_ days: [DailyMetric], context: IllnessSignalEngine.Context,
                                labels: [String: String] = [:], cycle: CycleState? = nil) -> Output? {
        guard let raw = prepare(days) else { return nil }
        var ctx = context
        ctx.baselineTrusted = raw.baselineTrusted
        let rawResult = IllnessSignalEngine.evaluate(raw.inputs, context: ctx, firedLabels: labels)
        let rawOutput = Output(result: rawResult, prepared: raw,
                               distance: IllnessDistance.evaluate(features: raw.distanceFeatures, correlation: nil),
                               cycleAdjusted: false)
        guard let offset = cycleOffsetToApply(days: days, prepared: raw, cycle: cycle),
              let adjusted = prepare(days, skinTempOffset: offset.skinTempC, restingHROffset: offset.restingHR) else {
            return rawOutput
        }
        let adjustedResult = IllnessSignalEngine.evaluate(adjusted.inputs, context: ctx, firedLabels: labels)
        guard rank(adjustedResult.level) < rank(rawResult.level) else { return rawOutput }
        return Output(result: adjustedResult, prepared: adjusted,
                      distance: IllnessDistance.evaluate(features: adjusted.distanceFeatures, correlation: nil),
                      cycleAdjusted: true)
    }

    /// The share of the baseline nights that lay in a second half (`CycleState.lutealDays`), 0 when none is known.
    static func baselineLutealShare(days: [DailyMetric], lutealDays: Set<String>) -> Double {
        let base = baselineNights(days)
        guard !base.isEmpty else { return 0 }
        return Double(base.filter { lutealDays.contains($0.day) }.count) / Double(base.count)
    }

    /// The offset to take off, or nil when any rule says the cycle may not explain the signals. Only the rise
    /// above the baseline's own mix of both halves is taken off (`baselineLutealShare`).
    static func cycleOffsetToApply(days: [DailyMetric], prepared: Prepared, cycle: CycleState?) -> LutealOffset? {
        // A logged start is the one thing that says where in the cycle today is; without it nothing is downgraded.
        guard let cycle, cycle.inSecondHalf, let day = cycle.cycleDay, let measured = cycle.offset,
              measured.cycles >= minimumOffsetCycles else { return nil }
        if let length = cycle.expectedLength, day > length + expectedPeriodGraceDays {
            return nil
        }
        let excess = 1 - baselineLutealShare(days: days, lutealDays: cycle.lutealDays)
        let offset = LutealOffset(skinTempC: max(0, measured.skinTempC) * excess,
                                  restingHR: max(0, measured.restingHR) * excess, cycles: measured.cycles)
        func fires(_ r: IllnessSignalEngine.SignalReading?) -> Bool {
            guard let r, r.present else { return false }
            return r.zIllnessward > IllnessSignalEngine.signalZThreshold
        }
        if fires(prepared.inputs.hrv) || fires(prepared.inputs.respiration) { return nil }
        if let up = prepared.deltas.skinTempUp, up > offset.skinTempC + skinTempMarginC { return nil }
        if let up = prepared.deltas.restingHRUp, Double(up) > offset.restingHR + restingHRMargin { return nil }
        return offset
    }

    /// The days of each cycle's second half, from two days after its measured rise to the day before the next
    /// start, and for the newest cycle up to `today`. Cycles without a rise add none.
    public static func lutealDays(cycles: [CycleTrainingPattern.Cycle], today: String) -> Set<String> {
        let sorted = cycles.sorted { $0.start < $1.start }
        var out: Set<String> = []
        for (index, cycle) in sorted.enumerated() {
            guard let shift = cycle.shift, var day = CyclePhaseEngine.shiftDay(shift, by: 2) else { continue }
            let end = index + 1 < sorted.count ? sorted[index + 1].start : (CyclePhaseEngine.shiftDay(today, by: 1) ?? today)
            var guardDays = 0
            while day < end, guardDays < 60 {
                out.insert(day)
                guard let next = CyclePhaseEngine.shiftDay(day, by: 1) else { break }
                day = next; guardDays += 1
            }
        }
        return out
    }

    static func rank(_ level: IllnessSignalEngine.Level) -> Int {
        switch level {
        case .quiet: return 0
        case .suppressed: return 1
        case .mild: return 2
        case .raised: return 3
        case .alreadyUnwell: return 4
        }
    }

    // MARK: - The wearer's own rise

    /// The median second-half rise (skin-temperature deviation and resting HR, luteal nights minus follicular
    /// nights) over the last `offsetCycles` completed cycles that show a measured rise, each with at least three
    /// nights on either side. Nil with fewer than `minimumOffsetCycles` such cycles.
    public static func lutealOffset(days: [DailyMetric], cycles: [CycleTrainingPattern.Cycle]) -> LutealOffset? {
        let sorted = cycles.sorted { $0.start < $1.start }
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var temps: [Double] = []
        var rhrs: [Double] = []
        for (index, cycle) in sorted.enumerated().reversed() where index + 1 < sorted.count {
            guard temps.count < offsetCycles, let shift = cycle.shift,
                  let follicularFrom = CyclePhaseEngine.shiftDay(cycle.start, by: cycle.periodDays),
                  let follicularTo = CyclePhaseEngine.shiftDay(shift, by: -1),
                  let lutealFrom = CyclePhaseEngine.shiftDay(shift, by: 2) else { continue }
            let next = sorted[index + 1].start
            let follicular = byDay.values.filter { $0.day >= follicularFrom && $0.day < follicularTo }
            let luteal = byDay.values.filter { $0.day >= lutealFrom && $0.day < next }
            func mean(_ xs: [Double]) -> Double? { xs.count >= 3 ? xs.reduce(0, +) / Double(xs.count) : nil }
            guard let tL = mean(luteal.compactMap(skinDeviation)), let tF = mean(follicular.compactMap(skinDeviation)),
                  let rL = mean(luteal.compactMap { $0.restingHr.map(Double.init) }),
                  let rF = mean(follicular.compactMap { $0.restingHr.map(Double.init) }) else { continue }
            temps.append(tL - tF)
            rhrs.append(rL - rF)
        }
        guard temps.count >= minimumOffsetCycles,
              let t = HealthspanVO2.median(temps), let r = HealthspanVO2.median(rhrs) else { return nil }
        return LutealOffset(skinTempC: t, restingHR: r, cycles: temps.count)
    }
}
