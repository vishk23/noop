import Foundation

// MARK: - Training Studio: regulation inside a session (plan point 5)
//
// The pure rules a guided session runs on every platform: what a target means for this athlete in pace and heart
// rate, what load the next set could carry after the last one, and the live endurance hints (pace, recovery, drift).
// Every rule only suggests. The screens offer, the wearer decides (TRAINING_LOAD_PLAN §9.2 rule 4); nothing here is
// said as injury protection or as a result promised from heart-rate steering (§9.2 rule 7, §9.5).
//
// Numbers follow docs/fork/training-studio/science.md where it speaks (§2 and §7 for critical-speed shares, §6 for
// load from repetitions in reserve and the autoregulation steps). The rest are NOOP engine defaults, labelled so.
//
// Analysis migration required: no. Nothing here is stored or derived from stored data.

/// A target read against the athlete: the bands a guided step holds and how sure they are.
public struct StudioResolvedTarget: Equatable, Sendable {
    public var effort: StudioEffort
    /// False when an absolute target (pace, heart rate, power) could not be read against the athlete; `effort` is then
    /// the target's own fallback and must not be shown as the wearer's effort.
    public var effortKnown: Bool
    /// Pace in seconds per kilometre, fastest to slowest.
    public var paceBand: ClosedRange<Int>?
    public var heartRateBand: ClosedRange<Int>?
    public var powerBand: ClosedRange<Int>?
    /// The weakest provenance among the athlete values the bands rest on (a population maximal heart rate makes the
    /// whole result `.population`); nil when no athlete value was used.
    public var basis: StudioEstimate.Basis?

    public init(effort: StudioEffort, effortKnown: Bool = true, paceBand: ClosedRange<Int>? = nil,
                heartRateBand: ClosedRange<Int>? = nil, powerBand: ClosedRange<Int>? = nil,
                basis: StudioEstimate.Basis? = nil) {
        self.effort = effort; self.effortKnown = effortKnown; self.paceBand = paceBand
        self.heartRateBand = heartRateBand; self.powerBand = powerBand; self.basis = basis
    }
}

/// Turns a `StudioTarget` into concrete bands for one athlete, and reads the effort of an absolute target.
public enum StudioTargetResolver {
    /// Share of critical speed per effort. Engine defaults:
    /// - easy ends at 0.80 CS: the first threshold sits at 82.3 % CS on average (Hunter 2024, science.md §2,
    ///   `easyCeilingFractionOfCS`);
    /// - tempo and threshold together span 0.88 to 1.00 CS, inside "threshold work 90 to 100 % CS" (science.md §7);
    /// - hard 1.05 to 1.15 CS, inside the interval range 1.05 to 1.20 CS (science.md §7); sprint from 1.15;
    /// - the recovery, steady and tempo split points are NOOP choices.
    public static let criticalSpeedShare: [StudioEffort: ClosedRange<Double>] = [
        .recovery: 0.60...0.70, .easy: 0.70...StudioConstants.easyCeilingFractionOfCS,
        .steady: StudioConstants.easyCeilingFractionOfCS...0.88, .tempo: 0.88...0.95,
        .threshold: 0.95...1.00, .hard: 1.05...1.15, .sprint: 1.15...1.30,
    ]

    /// Share of critical power per effort (cycling): the Coggan power levels read on CP instead of FTP (Allen and
    /// Coggan; CP and FTP agree within a few percent for most riders, Jones 2019). Every middle reads back as its own
    /// effort through `effort(ofCriticalPowerShare:)`. NOOP mapping, labelled so.
    public static let criticalPowerShare: [StudioEffort: ClosedRange<Double>] = [
        .recovery: 0.45...0.55, .easy: 0.56...StudioConstants.easyCeilingFractionOfCP, .steady: 0.76...0.87,
        .tempo: 0.88...0.94, .threshold: 0.95...1.02, .hard: 1.06...1.20, .sprint: 1.21...1.50,
    ]

    /// Share of critical swim speed per effort (slice 2, NOOP): CSS sits slightly above the maximal lactate steady
    /// state for many swimmers (Dekerle 2005), so threshold spans 0.97 to 1.01. Pace is shown per 100 m.
    public static let cssShare: [StudioEffort: ClosedRange<Double>] = [
        .recovery: 0.72...0.79, .easy: 0.80...0.88, .steady: 0.88...0.93, .tempo: 0.93...0.97,
        .threshold: 0.97...1.01, .hard: 1.02...1.08, .sprint: 1.10...1.20,
    ]

    /// Share of heart-rate reserve (Karvonen: rest + share x (max - rest)) per effort, used when the resting heart
    /// rate is known. Anchored on the ACSM intensity classes (Garber 2011, Med Sci Sports Exerc 43:1334-59: moderate
    /// 40 to 59 % HRR, vigorous 60 to 89 %, near-maximal from 90 %); the split points inside them are NOOP choices and
    /// not yet in science.md.
    public static let heartRateReserveShare: [StudioEffort: ClosedRange<Double>] = [
        .recovery: 0.30...0.50, .easy: 0.50...0.65, .steady: 0.65...0.75, .tempo: 0.75...0.82,
        .threshold: 0.82...0.89, .hard: 0.89...0.96, .sprint: 0.96...1.00,
    ]

    /// The app's five heart-rate zones as shares of maximal heart rate. Mirrors `HRZones.zoneEdges` (StrandAnalytics),
    /// which this package cannot import; a wearer's custom edges are passed in instead.
    public static let defaultZoneEdges: [Double] = [0.50, 0.60, 0.70, 0.80, 0.90, 1.00]

    /// The bands for `target`. Pace bands from critical speed are built for running only (the profile's critical
    /// speed is a running value); a pace the wearer typed is kept for any family. Without a measured or personal
    /// maximal heart rate, `populationMaxHeartRate` (the app's one age-based resolver) is used and the result is
    /// flagged `.population`. Without either, no heart-rate band is made: unknown stays unknown (§9.2 rule 2).
    public static func resolve(_ target: StudioTarget, profile: AthleteProfile?, family: PlannedDay.Family = .running,
                               populationMaxHeartRate: Double? = nil,
                               zoneEdges: [Double] = defaultZoneEdges) -> StudioResolvedTarget {
        let a = Athlete(profile: profile, family: family, populationMax: populationMaxHeartRate)
        let edges = zoneEdges.count == 6 ? zoneEdges : defaultZoneEdges
        switch target {
        case .effort(let e):
            let pace = a.cs.flatMap { cs in criticalSpeedShare[e].map { paceBand(share: $0, cs: cs.value) } }
                ?? a.css.flatMap { css in cssShare[e].map { paceBand(share: $0, cs: css.value) } }
            let power = a.cp.flatMap { cp in criticalPowerShare[e].map { powerBand(share: $0, cp: cp.value) } }
            let hr = heartRateBand(effort: e, athlete: a, edges: edges)
            return StudioResolvedTarget(effort: e, paceBand: pace, heartRateBand: hr.band, powerBand: power,
                                        basis: weakest([pace == nil ? nil : (a.cs ?? a.css)?.basis,
                                                        power == nil ? nil : a.cp?.basis] + hr.bases))
        case .cssShare(let low, let high):
            let e = effort(ofCSSShare: (low + high) / 2)
            guard let css = a.css, low > 0, high >= low else { return StudioResolvedTarget(effort: e) }
            return StudioResolvedTarget(effort: e, paceBand: paceBand(share: low...high, cs: css.value),
                                        basis: css.basis)
        case .criticalPowerShare(let low, let high):
            let e = effort(ofCriticalPowerShare: (low + high) / 2)
            guard let cp = a.cp, low > 0, high >= low else { return StudioResolvedTarget(effort: e) }
            return StudioResolvedTarget(effort: e, powerBand: powerBand(share: low...high, cp: cp.value),
                                        basis: cp.basis)
        case .zone(let z):
            let zone = min(max(z, 1), 5)
            guard let top = a.maxHR else { return StudioResolvedTarget(effort: target.effort) }
            let band = Int((edges[zone - 1] * top.value).rounded())...Int((edges[zone] * top.value).rounded())
            return StudioResolvedTarget(effort: target.effort, heartRateBand: band, basis: top.basis)
        case .criticalSpeedShare(let low, let high):
            let e = effort(ofCriticalSpeedShare: (low + high) / 2)
            guard let cs = a.cs, low > 0, high >= low else { return StudioResolvedTarget(effort: e) }
            return StudioResolvedTarget(effort: e, paceBand: paceBand(share: low...high, cs: cs.value), basis: cs.basis)
        case .pace(let fast, let slow):
            let band = min(fast, slow)...max(fast, slow)
            guard let cs = a.cs, band.lowerBound > 0 else {
                return StudioResolvedTarget(effort: target.effort, effortKnown: false, paceBand: band)
            }
            let speed = (1000 / Double(band.lowerBound) + 1000 / Double(band.upperBound)) / 2
            let e = effort(ofCriticalSpeedShare: speed / cs.value)
            return StudioResolvedTarget(effort: e, paceBand: band, basis: cs.basis)
        case .heartRate(let low, let high):
            let band = min(low, high)...max(low, high)
            let middle = Double(band.lowerBound + band.upperBound) / 2
            guard let read = effort(ofHeartRate: middle, athlete: a, edges: edges) else {
                return StudioResolvedTarget(effort: target.effort, effortKnown: false, heartRateBand: band)
            }
            return StudioResolvedTarget(effort: read.effort, heartRateBand: band, basis: weakest(read.bases))
        case .power(let low, let high):
            let band = min(low, high)...max(low, high)
            // Without a critical power a band of watts carries no effort of its own.
            guard let cp = a.cp, band.lowerBound > 0 else {
                return StudioResolvedTarget(effort: target.effort, effortKnown: false, powerBand: band)
            }
            let middle = Double(band.lowerBound + band.upperBound) / 2
            return StudioResolvedTarget(effort: effort(ofCriticalPowerShare: middle / cp.value), powerBand: band,
                                        basis: cp.basis)
        }
    }

    /// The effort of `target` for this athlete, or nil when an absolute target cannot be read (no critical speed for
    /// a pace, no maximal heart rate for a heart rate, no critical power for watts).
    public static func effort(of target: StudioTarget, profile: AthleteProfile?, family: PlannedDay.Family = .running,
                              populationMaxHeartRate: Double? = nil) -> StudioEffort? {
        let r = resolve(target, profile: profile, family: family, populationMaxHeartRate: populationMaxHeartRate)
        return r.effortKnown ? r.effort : nil
    }

    /// The effort a share of critical speed stands for. Cut points are the lower edges of `criticalSpeedShare`, with
    /// the gap between threshold and hard split at 1.02 CS (critical speed itself carries about 2 % error,
    /// science.md §7 fit gate), so every band, edges and middle, reads back as its own effort. A band of pace, heart
    /// rate or share reads as the effort of its middle, which survives the rounding of its edges to whole numbers.
    public static func effort(ofCriticalSpeedShare share: Double) -> StudioEffort {
        switch share {
        case ..<0.70: return .recovery
        case ..<StudioConstants.easyCeilingFractionOfCS: return .easy
        case ..<0.88: return .steady
        case ..<0.95: return .tempo
        case ..<1.02: return .threshold
        case ..<1.15: return .hard
        default: return .sprint
        }
    }

    /// The effort a share of critical swim speed stands for (the lower edges of `cssShare`, hard from 1.015).
    public static func effort(ofCSSShare share: Double) -> StudioEffort {
        switch share {
        case ..<0.80: return .recovery
        case ..<0.88: return .easy
        case ..<0.93: return .steady
        case ..<0.97: return .tempo
        case ..<1.015: return .threshold
        case ..<1.09: return .hard
        default: return .sprint
        }
    }

    /// The effort a share of critical power stands for: the lower edges of `criticalPowerShare`, the gap between
    /// threshold and hard split at 1.03 (cut points 0.56, 0.76, 0.88, 0.95, 1.03, 1.21).
    public static func effort(ofCriticalPowerShare share: Double) -> StudioEffort {
        switch share {
        case ..<0.56: return .recovery
        case ..<0.76: return .easy
        case ..<0.88: return .steady
        case ..<0.95: return .tempo
        case ..<1.03: return .threshold
        case ..<1.21: return .hard
        default: return .sprint
        }
    }

    /// The effort a share of heart-rate reserve stands for (lower edges of `heartRateReserveShare`). Heart rate never
    /// reads as a sprint: it lags too far behind efforts of a few seconds to show one.
    public static func effort(ofHeartRateReserveShare share: Double) -> StudioEffort {
        switch share {
        case ..<0.50: return .recovery
        case ..<0.65: return .easy
        case ..<0.75: return .steady
        case ..<0.82: return .tempo
        case ..<0.89: return .threshold
        default: return .hard
        }
    }

    // MARK: Internals

    /// The athlete values the resolver reads, each with its provenance.
    private struct Athlete {
        var cs: StudioEstimate?
        var cp: StudioEstimate?
        var css: StudioEstimate?
        var maxHR: StudioEstimate?
        var rest: StudioEstimate?

        init(profile: AthleteProfile?, family: PlannedDay.Family, populationMax: Double?) {
            cs = family == .running ? profile?.criticalSpeed.flatMap { $0.value > 0 ? $0 : nil } : nil
            cp = family == .cycling ? profile?.criticalPower.flatMap { $0.value > 0 ? $0 : nil } : nil
            css = family == .swimming ? profile?.criticalSwimSpeed.flatMap { $0.value > 0 ? $0 : nil } : nil
            if let m = profile?.maxHeartRate, m.value > 0 { maxHR = m }
            else if let p = populationMax, p > 0 { maxHR = StudioEstimate(value: p, basis: .population) }
            if let r = profile?.restingHeartRate, let m = maxHR, r.value > 0, r.value < m.value { rest = r }
        }
    }

    private static func paceBand(share: ClosedRange<Double>, cs: Double) -> ClosedRange<Int> {
        let fast = Int((1000 / (cs * share.upperBound)).rounded())
        let slow = Int((1000 / (cs * share.lowerBound)).rounded())
        return min(fast, slow)...max(fast, slow)
    }

    private static func powerBand(share: ClosedRange<Double>, cp: Double) -> ClosedRange<Int> {
        Int((cp * share.lowerBound).rounded())...Int((cp * share.upperBound).rounded())
    }

    private static func heartRateBand(effort: StudioEffort, athlete a: Athlete,
                                      edges: [Double]) -> (band: ClosedRange<Int>?, bases: [StudioEstimate.Basis?]) {
        guard let top = a.maxHR else { return (nil, []) }
        if let rest = a.rest, let share = heartRateReserveShare[effort] {
            let reserve = top.value - rest.value
            let low = Int((rest.value + share.lowerBound * reserve).rounded())
            let high = Int((rest.value + share.upperBound * reserve).rounded())
            return (low...high, [top.basis, rest.basis])
        }
        let z = effort.zone
        return (Int((edges[z - 1] * top.value).rounded())...Int((edges[z] * top.value).rounded()), [top.basis])
    }

    private static func effort(ofHeartRate bpm: Double, athlete a: Athlete,
                               edges: [Double]) -> (effort: StudioEffort, bases: [StudioEstimate.Basis?])? {
        guard let top = a.maxHR else { return nil }
        if let rest = a.rest {
            return (effort(ofHeartRateReserveShare: (bpm - rest.value) / (top.value - rest.value)),
                    [top.basis, rest.basis])
        }
        let share = bpm / top.value
        let zone = (1...5).last { share >= edges[$0 - 1] } ?? 1
        return (StudioTarget.zone(zone).effort, [top.basis])
    }

    /// The weakest of several provenances: population below personal below measured.
    static func weakest(_ bases: [StudioEstimate.Basis?]) -> StudioEstimate.Basis? {
        let known = bases.compactMap { $0 }
        if known.contains(.population) { return .population }
        if known.contains(.personal) { return .personal }
        return known.isEmpty ? nil : .measured
    }
}

/// Live rules inside a session: the next set's load, pace hints, recovery ends and heart-rate drift.
public enum SessionRegulation {

    // MARK: Strength

    /// Above this many repetitions to failure (reps + RIR) no load is derived from the estimate. Mirrors
    /// `OneRepMax.maxRepsForEstimate` (StrandAnalytics) and science.md §6 rule 8.
    public static let maxRepsToFailure = 12
    /// Self-reported RIR is read as plus or minus one repetition (Halperin 2022, science.md §6 rule 7), so a load
    /// changes only when the reserve is off its target by at least two (science.md §6 (d)).
    public static let rirChangeThreshold = 2 * StudioConstants.rirReportError
    /// Largest rise offered after one set: the top of `StudioConstants.autoregLoadUp` (5 %, science.md §6 (d), a NOOP
    /// choice). A fall is not capped: a set far harder than planned may need more.
    public static let maxRiseShare = StudioConstants.autoregLoadUp.upperBound
    /// The steps used when the estimate cannot be read (over `maxRepsToFailure`, or a reserve outside 0 to 4): the
    /// low end of `StudioConstants.autoregLoadUp` (+2.5 %) when the set was clearly easier, `autoregLoadDown` (-5 %)
    /// when clearly harder.
    public static let fallbackRiseShare = StudioConstants.autoregLoadUp.lowerBound
    public static let fallbackDropShare = StudioConstants.autoregLoadDown

    /// Estimated one-repetition maximum of a set. The app's one formula, Epley `w x (1 + r/30)` with `r` = reps plus
    /// the reserve when one was logged, a single effective repetition returning the weight itself, a reserve only
    /// from 0 to 4 and no estimate above 12 effective repetitions. Mirrors `OneRepMax.epley(weightKg:reps:rir:)` in
    /// StrandAnalytics, which this package cannot import; the two must stay identical.
    public static func e1RM(weightKg: Double, reps: Int, rir: Double? = nil) -> Double? {
        guard weightKg > 0, reps >= 1 else { return nil }
        let effective: Double
        if let rir {
            guard rir.isFinite, (0...4).contains(rir) else { return nil }
            effective = Double(reps) + rir
        } else {
            effective = Double(reps)
        }
        guard effective <= Double(maxRepsToFailure) else { return nil }
        return effective == 1 ? weightKg : weightKg * (1 + effective / 30)
    }

    /// Share of the estimated maximum that leaves `repsToFailure` repetitions in the bar (reps + RIR): the Epley
    /// inverse `1 / (1 + r/30)`, 1.0 at one repetition, nil above `maxRepsToFailure` (science.md §6 rule 8). The same
    /// formula as `e1RM`, so a set's estimate and the load derived back from it agree exactly. Against the RPE chart
    /// of Helms 2016 (Expert) it reads within about 1 to 3.5 percentage points over 2 to 12 repetitions to failure,
    /// slightly lighter at the high end (NOOP comparison; check against the full chart before a screen shows it).
    public static func percentOf1RM(repsToFailure r: Double) -> Double? {
        guard r.isFinite, r >= 1, r <= Double(maxRepsToFailure) else { return nil }
        return r == 1 ? 1 : 1 / (1 + r / 30)
    }

    /// `percentOf1RM` for whole repetitions to failure, 1 to 12, for display and tests.
    public static var percentTable: [Int: Double] {
        Dictionary(uniqueKeysWithValues: (1...maxRepsToFailure).map { ($0, percentOf1RM(repsToFailure: Double($0))!) })
    }

    /// The load to offer for the next set, rounded down to the plate step, or nil when nothing can be said.
    ///
    /// - A last set inside the rep range and less than `rirChangeThreshold` off the target reserve (or with none logged)
    ///   keeps its load: the difference is inside the reporting error.
    /// - Otherwise today's estimate comes from the last set (`e1RM`) and the load from the top of the rep range at the
    ///   target reserve (the same aim `TestWeekCheck` uses), at most `maxRiseShare` above the last load.
    /// - Out of the formula's domain the fixed steps apply.
    /// - With no set done yet, the profile's `e1RM` and the same aim give the first load.
    ///
    /// The result is an offer for the screen to show with its reason; it never changes a plan by itself.
    public static func nextSetLoad(e1RM profileE1RM: Double?, targetRepsMin: Int, targetRepsMax: Int,
                                   targetRIR: Double, lastSet: (weightKg: Double, reps: Int, rir: Double?)?,
                                   weightStepKg: Double) -> Double? {
        let step = max(0.5, weightStepKg)
        let low = max(1, min(targetRepsMin, targetRepsMax)), top = max(low, targetRepsMax)
        let aim = percentOf1RM(repsToFailure: Double(top) + max(0, targetRIR))
        func down(_ kg: Double) -> Double? {
            let r = (kg / step + 1e-9).rounded(.down) * step
            return r > 0 ? r : nil
        }
        guard let last = lastSet, last.weightKg > 0, last.reps >= 0 else {
            guard let e = profileE1RM, e > 0, let aim else { return nil }
            return down(e * aim)
        }
        let inRange = (low...top).contains(last.reps)
        let delta = last.rir.map { $0 - targetRIR }
        if inRange, abs(delta ?? 0) < rirChangeThreshold { return last.weightKg }
        let easier = last.reps > top || (delta ?? 0) >= rirChangeThreshold
        let raw: Double
        if last.reps >= 1, let today = e1RM(weightKg: last.weightKg, reps: last.reps, rir: last.rir), let aim {
            raw = min(today * aim, last.weightKg * (1 + maxRiseShare))
        } else {
            raw = last.weightKg * (easier ? 1 + fallbackRiseShare : 1 - fallbackDropShare)
        }
        return down(raw)
    }

    /// The load to offer for the next open working set after set `index` was done with a reserve logged (RIR, or RPE
    /// read as 10 − RPE): `nextSetLoad` over the next set's repetitions at `targetRIR`. Nil when nothing was logged,
    /// no set is open or the offer equals what the next set already holds. An offer, never a change by itself.
    public static func nextSetOffer(sets: [NativeWorkoutSet], completed index: Int, targetRIR: Double = 2,
                                    weightStepKg: Double) -> (setIndex: Int, weightKg: Double)? {
        guard sets.indices.contains(index) else { return nil }
        let done = sets[index]
        guard done.phase == .work, done.isCompleted, let weight = done.weightKg, weight > 0, let reps = done.reps,
              let effort = done.effort else { return nil }
        let rir = effort.scale == .rir ? effort.value : 10 - effort.value
        guard let next = sets.indices.first(where: { $0 > index && sets[$0].phase == .work && !sets[$0].isCompleted })
        else { return nil }
        let target = sets[next].reps ?? reps
        guard let kg = nextSetLoad(e1RM: nil, targetRepsMin: target, targetRepsMax: target, targetRIR: targetRIR,
                                   lastSet: (weight, reps, rir), weightStepKg: weightStepKg),
              abs(kg - (sets[next].weightKg ?? weight)) >= 0.01 else { return nil }
        return (next, kg)
    }

    /// A back-off set's load from the top set: `backoffShare` (clamped to 0.5 to 1.0) of the top set, rounded down to
    /// the plate step and never below one step.
    public static func topSetBackoff(topSetKg: Double, backoffShare: Double, weightStepKg: Double) -> Double {
        let step = max(0.5, weightStepKg)
        let raw = max(0, topSetKg) * min(max(backoffShare, 0.5), 1.0)
        return max(step, (raw / step + 1e-9).rounded(.down) * step)
    }

    // MARK: Endurance

    /// How far outside the pace band (share of the band's edge) the pace must go before a hint starts, and how far
    /// back inside it must come before the hint ends. The gap between the two is the hysteresis that keeps GPS noise
    /// from flapping the cue. NOOP choices: 3 % is about 9 s/km at 5:00/km, above the scatter of a smoothed phone
    /// pace; the caller passes a pace smoothed over about 30 s.
    public static let paceEnterShare = 0.03
    public static let paceExitShare = 0.01

    /// The pace hint for `current` (s/km) against `band`, given the hint now showing: `.slowDown`, `.speedUp` or
    /// `.holdIt`. Nil for a pace that cannot be read (no GPS fix, standing still). The screen speaks only when the
    /// returned value differs from `previous`.
    public static func paceFeedback(current: Double, band: ClosedRange<Int>,
                                    previous: GuidedStep.Cue? = nil) -> GuidedStep.Cue? {
        guard current.isFinite, current > 0, band.lowerBound > 0 else { return nil }
        let fast = Double(band.lowerBound), slow = Double(band.upperBound)
        let tooFast = current < fast * (1 - paceEnterShare), tooSlow = current > slow * (1 + paceEnterShare)
        switch previous {
        case .slowDown?:
            if tooSlow { return .speedUp }
            return current >= fast * (1 + paceExitShare) ? .holdIt : .slowDown
        case .speedUp?:
            if tooFast { return .slowDown }
            return current <= slow * (1 - paceExitShare) ? .holdIt : .speedUp
        default:
            return tooFast ? .slowDown : tooSlow ? .speedUp : .holdIt
        }
    }

    /// Where a step that ends by itself stands.
    public enum StepEnd: String, Codable, Sendable {
        case running
        /// The heart rate fell below the target, or a timed step ran its time.
        case reached
        /// A heart-rate recovery hit its cap before the heart rate came down; the screen says so plainly, never as a
        /// fault.
        case capped
    }

    /// A heart-rate recovery cannot end in its first seconds, so one low optical reading at the turn cannot skip it
    /// (NOOP choice).
    public static let minRecoverySeconds = 10

    /// Whether `step` is over after `elapsedS` seconds: `.untilHeartRateBelow` ends when the heart rate is below its
    /// value (after `minRecoverySeconds`) or at its cap; a timed step at its time. Distance and open steps end by other
    /// signals and stay `.running` here. A missing heart rate waits for the cap.
    public static func recoveryDone(heartRate: Int?, step: StudioStepLength, elapsedS: Int) -> StepEnd {
        switch step {
        case .untilHeartRateBelow(let bpm, let cap):
            if let hr = heartRate, hr > 0, hr < bpm, elapsedS >= minRecoverySeconds { return .reached }
            return elapsedS >= cap ? .capped : .running
        case .seconds(let n):
            return elapsedS >= n ? .reached : .running
        case .meters, .open:
            return .running
        }
    }

    /// One reading during a steady step.
    public struct DriftSample: Equatable, Sendable {
        public var elapsedS: Int
        public var heartRate: Double
        public var paceSPerKm: Double
        public init(elapsedS: Int, heartRate: Double, paceSPerKm: Double) {
            self.elapsedS = elapsedS; self.heartRate = heartRate; self.paceSPerKm = paceSPerKm
        }
    }

    /// Aerobic decoupling of a steady step and whether a shorter version may be offered.
    public struct DriftNotice: Equatable, Sendable {
        /// Fall in speed per heartbeat from the first to the second half, percent (Pa:HR decoupling).
        public var decouplingPercent: Double
        /// True above `driftOfferPercent`: the screen may offer to shorten the step, as an offer with its reason.
        public var offerShorter: Bool
    }

    /// The drift rule only reads steps at least this long (20 min), skips this warm-up (5 min, while heart rate
    /// settles), offers above this decoupling (8 %), and needs the two halves' speeds within 5 % ("constant pace").
    /// NOOP instrumentation-grade choices: decoupling under about 5 % is the usual mark of a steady aerobic effort
    /// (Friel, practice; Smyth 2022 for decoupling in marathons, science.md §7), so 8 % keeps clear of noise. Heat,
    /// fluids and hills move it too; it is a hint, not a diagnosis, and it never shortens a step on its own.
    public static let driftMinElapsedS = 20 * 60
    public static let driftSkipS = 5 * 60
    public static let driftOfferPercent = 8.0
    public static let driftSteadyPaceShare = 0.05

    /// The drift reading for a step of `effort`, or nil when the rule does not apply: an effort above steady, under
    /// `driftMinElapsedS`, too few readings, or a pace that changed between the halves.
    public static func driftNotice(samples: [DriftSample], effort: StudioEffort?) -> DriftNotice? {
        guard let effort, effort <= .steady else { return nil }
        let usable = samples.filter {
            $0.elapsedS >= driftSkipS && $0.heartRate > 0 && $0.paceSPerKm > 0
                && $0.heartRate.isFinite && $0.paceSPerKm.isFinite
        }.sorted { $0.elapsedS < $1.elapsedS }
        guard let end = usable.last?.elapsedS, end >= driftMinElapsedS else { return nil }
        let mid = (driftSkipS + end) / 2
        let first = usable.filter { $0.elapsedS < mid }, second = usable.filter { $0.elapsedS >= mid }
        guard first.count >= 5, second.count >= 5 else { return nil }
        func mean(_ xs: [Double]) -> Double { xs.reduce(0, +) / Double(xs.count) }
        let v1 = mean(first.map { 1000 / $0.paceSPerKm }), v2 = mean(second.map { 1000 / $0.paceSPerKm })
        guard abs(v2 - v1) / v1 <= driftSteadyPaceShare else { return nil }
        let ef1 = v1 / mean(first.map(\.heartRate)), ef2 = v2 / mean(second.map(\.heartRate))
        let percent = (ef1 - ef2) / ef1 * 100
        return DriftNotice(decouplingPercent: percent, offerShorter: percent > driftOfferPercent)
    }
}
