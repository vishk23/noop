import Foundation
import StrandAnalytics
import StrandTraining

// MARK: - Training Studio: what a finished block teaches the athlete model (plan point 9)
//
// After each block the prediction (`PlanSimulation`'s outlooks and load curve) is set beside what happened. Two
// questions, kept apart:
//
//   1. Per goal: did the measured value land inside the predicted band? That is a plain comparison, said as inside,
//      above or below, never as a score.
//   2. Per parameter of the athlete model (weekly strength gain, recovery hours, adherence, share of a session kept,
//      critical speed): does this block clearly differ from what the model had learned before? The block's own
//      observations are compared with the observations the prior rested on by Welch's test (the one the
//      with/without comparisons use, `BehaviorInsights.effect`), and the ONE significance rule of the core
//      (`SignificanceRule`, Benjamini–Hochberg over the whole review as one family, each side needing
//      `BehaviorInsights.minGroupForSignificance` observations) decides whether a difference is clear. Only a clear
//      difference yields a suggestion, and the suggestion is the prior moved by the model's one shrinkage rule
//      (`StudioEstimate.shrunk`), never replaced by one block. Everything else reads "still unclear".
//   A goal miss is called clear only when the parameter its prediction rested on clearly differs in this block
//   (strength from the gain rate, race time from critical speed, the WHO minutes from adherence): a single number
//   outside a band is not evidence about the wearer by itself.
//
// Codes, not sentences: both platforms word the screen "What your training shows about you" from them, and the coach
// can name them. No stored state: the caller stores the review and applies a suggestion only on the wearer's tap
// (§9.2 rule 4).
//
// Analysis migration required: no. Computed on read from stored predictions and observations; nothing is stored here.

/// What one finished block showed.
public struct BlockReview: Codable, Equatable, Sendable {

    /// A parameter of the athlete model a block can say something about.
    public enum Parameter: String, Codable, CaseIterable, Sendable {
        /// Relative weekly gain of the main lifts' estimated 1RM (`AthleteProfile.strengthGainPerWeek`).
        case strengthGainPerWeek
        /// Hours until Charge returned to the usual after a session (`AthleteProfile.recoveryHours`; qualifier: kind).
        case recoveryHours
        /// Share of planned sessions done (`AthleteProfile.adherenceByWeekday`; qualifier: weekday, or none for all).
        case adherence
        /// Share of a planned session's length trained (`AthleteProfile.durationKept`).
        case durationKept
        /// Critical speed, metres per second (`AthleteProfile.criticalSpeed`).
        case criticalSpeed
    }

    /// Where a measured goal value landed against its predicted band.
    public enum Placement: String, Codable, CaseIterable, Sendable {
        case inside
        /// Better than the band (faster for a race time, more for the others).
        case better
        /// Worse than the band.
        case worse
        /// No band was predicted (the data for one was missing).
        case noPrediction
        /// Nothing was measured at the end of the block.
        case notMeasured
    }

    /// How a parameter of this block compares with what the model had learned.
    public enum Verdict: String, Codable, CaseIterable, Sendable {
        /// Clearly higher than before by the one significance rule.
        case clearlyHigher
        /// Clearly lower than before.
        case clearlyLower
        /// Enough observations, no clear difference.
        case unclear
        /// Too few observations on one side for the rule to decide.
        case notEnough
    }

    public struct GoalResult: Codable, Equatable, Sendable {
        public var goalId: String
        public var measure: StudioGoalOutlook.Measure
        public var predicted: StudioEstimate?
        public var actual: Double?
        public var placement: Placement
        /// The parameter the prediction rested on, and whether this block clearly differs in it.
        public var restsOn: Parameter?
        public var clear: Bool
    }

    public struct Adjustment: Codable, Equatable, Sendable {
        public var parameter: Parameter
        /// The weekday, recovery kind or lift the parameter belongs to, when it has one.
        public var qualifier: String?
        /// Mean of the observations the prior rested on, and of this block's.
        public var before: Double
        public var during: Double
        public var observationsBefore: Int
        public var observationsDuring: Int
        /// The Welch p-value and the family-corrected decision.
        public var pValue: Double?
        public var verdict: Verdict
        /// The prior moved towards this block by the shrinkage rule; nil unless the verdict is clear.
        public var suggestion: StudioEstimate?
    }

    /// Planned against done load of the block on one lane, in the lane's units.
    public struct LoadResult: Codable, Equatable, Sendable {
        public var planned: Double
        public var done: Double
        /// Days the actual lane had an observation for, of the block's days.
        public var observedDays: Int
        public var blockDays: Int
        /// Done over planned, nil when nothing was planned.
        public var keptShare: Double? { planned > 0 ? done / planned : nil }
    }

    /// One line for "What your training shows about you".
    public struct Finding: Codable, Equatable, Hashable, Sendable {
        public enum Code: String, Codable, CaseIterable, Sendable {
            case goalInsideBand, goalBetterThanBand, goalWorseThanBand
            case strengthGainFaster, strengthGainSlower
            case recoverySlower, recoveryFaster
            case adherenceHigher, adherenceLower
            case durationKeptHigher, durationKeptLower
            case criticalSpeedHigher, criticalSpeedLower
            /// Enough data, no clear difference: the model keeps what it had.
            case stillUnclear
            /// Too little data this block to say anything.
            case needsMoreData
        }
        public var code: Code
        public var goalId: String?
        public var parameter: Parameter?
        public var qualifier: String?
        /// The numbers the sentence needs, as strings so both platforms format them.
        public var values: [String: String]
    }

    public var goals: [GoalResult]
    public var adjustments: [Adjustment]
    public var load: LoadResult?
    public var findings: [Finding]
}

public enum ModelLearning {

    /// What the block was predicted to do: the forecast `PlanSimulation.run` gave before it started.
    public struct Prediction: Equatable, Sendable {
        public var forecast: StudioForecast
        /// The block's first and last day (yyyy-MM-dd).
        public var startDay: String
        public var endDay: String
        public init(forecast: StudioForecast, startDay: String, endDay: String) {
            self.forecast = forecast; self.startDay = startDay; self.endDay = endDay
        }
    }

    /// Observations of one parameter: those the prior was learned from, and this block's.
    public struct Samples: Equatable, Sendable {
        public var parameter: BlockReview.Parameter
        public var qualifier: String?
        public var before: [Double]
        public var during: [Double]
        public init(parameter: BlockReview.Parameter, qualifier: String? = nil, before: [Double], during: [Double]) {
            self.parameter = parameter; self.qualifier = qualifier
            self.before = before.filter(\.isFinite); self.during = during.filter(\.isFinite)
        }
    }

    /// What happened in the block.
    public struct Observed: Equatable, Sendable {
        /// The goal's measured value at the block's end, by goal id, in the outlook's measure.
        public var goalValues: [String: Double]
        public var samples: [Samples]
        /// The lane's actual daily load over the block (the same lane the forecast was run on), or nil.
        public var dailyLoad: [TrainingLoadEngine.DailyLoad]?
        public init(goalValues: [String: Double] = [:], samples: [Samples] = [],
                    dailyLoad: [TrainingLoadEngine.DailyLoad]? = nil) {
            self.goalValues = goalValues; self.samples = samples; self.dailyLoad = dailyLoad
        }
    }

    /// The parameter a goal measure's prediction rests on.
    public static func parameter(for measure: StudioGoalOutlook.Measure) -> BlockReview.Parameter? {
        switch measure {
        case .raceTimeS, .criticalSpeed: return .criticalSpeed
        case .oneRepMaxKg: return .strengthGainPerWeek
        case .activeMinutesPerWeek: return .adherence
        case .hardSetsPerWeek: return nil
        }
    }

    /// Reviews a finished block.
    public static func review(block: Prediction, actual: Observed) -> BlockReview {
        let adjustments = decide(actual.samples)
        let clearParameters = Set(adjustments.filter { $0.verdict == .clearlyHigher || $0.verdict == .clearlyLower }
            .map(\.parameter))

        let goals = block.forecast.outlooks.map { outlook -> BlockReview.GoalResult in
            let value = actual.goalValues[outlook.goalId]
            let placement = place(value, in: outlook.expected, lowerIsBetter: outlook.measure == .raceTimeS)
            let restsOn = parameter(for: outlook.measure)
            let missed = placement == .better || placement == .worse
            return BlockReview.GoalResult(goalId: outlook.goalId, measure: outlook.measure, predicted: outlook.expected,
                                          actual: value, placement: placement, restsOn: restsOn,
                                          clear: missed && restsOn.map(clearParameters.contains) == true)
        }

        var load: BlockReview.LoadResult?
        if let daily = actual.dailyLoad {
            let inBlock = { (day: String) in day >= block.startDay && day <= block.endDay }
            let planned = block.forecast.days.filter { inBlock($0.day) }.reduce(0) { $0 + $1.load }
            let observed = daily.filter { inBlock($0.day) }.compactMap(\.load)
            load = BlockReview.LoadResult(planned: planned, done: observed.reduce(0, +), observedDays: observed.count,
                                          blockDays: (StudioDay.days(from: block.startDay, to: block.endDay) ?? -1) + 1)
        }

        return BlockReview(goals: goals, adjustments: adjustments, load: load,
                           findings: findings(goals: goals, adjustments: adjustments))
    }

    /// Where `value` lands against `band`.
    static func place(_ value: Double?, in band: StudioEstimate?, lowerIsBetter: Bool) -> BlockReview.Placement {
        guard let band else { return .noPrediction }
        guard let value else { return .notMeasured }
        if value >= band.low && value <= band.high { return .inside }
        let above = value > band.high
        return above != lowerIsBetter ? .better : .worse
    }

    /// The one significance rule over every parameter of the review as one family.
    static func decide(_ samples: [Samples]) -> [BlockReview.Adjustment] {
        let minimum = BehaviorInsights.minGroupForSignificance
        let tests = samples.map(welch)
        let clear = SignificanceRule.clear(pValues: tests.map { $0?.pApprox ?? .nan },
                                           pairs: samples.map { min($0.before.count, $0.during.count) },
                                           minimum: minimum)
        return samples.indices.map { i in
            let s = samples[i]
            let before = mean(s.before), during = mean(s.during)
            let verdict: BlockReview.Verdict
            if min(s.before.count, s.during.count) < minimum || tests[i] == nil { verdict = .notEnough }
            else if !clear[i] { verdict = .unclear }
            else { verdict = during > before ? .clearlyHigher : .clearlyLower }
            var suggestion: StudioEstimate?
            if verdict == .clearlyHigher || verdict == .clearlyLower {
                suggestion = StudioEstimate.shrunk(personal: during, observations: s.during.count, prior: before,
                                                   priorStrength: Double(s.before.count),
                                                   spread: standardDeviation(s.during, mean: during))
            }
            return BlockReview.Adjustment(parameter: s.parameter, qualifier: s.qualifier, before: before, during: during,
                                          observationsBefore: s.before.count, observationsDuring: s.during.count,
                                          pValue: tests[i]?.pApprox, verdict: verdict, suggestion: suggestion)
        }
    }

    /// Welch's test of this block against the prior's observations, through the comparison the with/without screens
    /// use. Its inputs are keyed by day; the keys here only keep the two groups apart.
    static func welch(_ s: Samples) -> BehaviorEffect? {
        var values: [String: Double] = [:]
        for (k, v) in s.during.enumerated() { values["during-\(k)"] = v }
        for (k, v) in s.before.enumerated() { values["before-\(k)"] = v }
        return BehaviorInsights.effect(behaviorDays: Set(s.during.indices.map { "during-\($0)" }),
                                       controlDays: Set(s.before.indices.map { "before-\($0)" }),
                                       outcomeByDay: values, behavior: s.parameter.rawValue, outcome: "block")
    }

    static func mean(_ x: [Double]) -> Double { x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count) }

    static func standardDeviation(_ x: [Double], mean m: Double) -> Double {
        guard x.count >= 2 else { return 0 }
        return (x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count - 1)).squareRoot()
    }

    static func findings(goals: [BlockReview.GoalResult], adjustments: [BlockReview.Adjustment]) -> [BlockReview.Finding] {
        var out: [BlockReview.Finding] = []
        for g in goals {
            let code: BlockReview.Finding.Code
            switch g.placement {
            case .inside: code = .goalInsideBand
            case .better: code = .goalBetterThanBand
            case .worse: code = .goalWorseThanBand
            case .noPrediction, .notMeasured: continue
            }
            var values: [String: String] = ["clear": g.clear ? "1" : "0"]
            if let a = g.actual { values["actual"] = String(a) }
            if let p = g.predicted { values["low"] = String(p.low); values["high"] = String(p.high) }
            out.append(.init(code: code, goalId: g.goalId, parameter: g.restsOn, qualifier: nil, values: values))
        }
        for a in adjustments {
            let code: BlockReview.Finding.Code
            switch (a.verdict, a.parameter) {
            case (.notEnough, _): code = .needsMoreData
            case (.unclear, _): code = .stillUnclear
            case (.clearlyHigher, .strengthGainPerWeek): code = .strengthGainFaster
            case (.clearlyLower, .strengthGainPerWeek): code = .strengthGainSlower
            case (.clearlyHigher, .recoveryHours): code = .recoverySlower
            case (.clearlyLower, .recoveryHours): code = .recoveryFaster
            case (.clearlyHigher, .adherence): code = .adherenceHigher
            case (.clearlyLower, .adherence): code = .adherenceLower
            case (.clearlyHigher, .durationKept): code = .durationKeptHigher
            case (.clearlyLower, .durationKept): code = .durationKeptLower
            case (.clearlyHigher, .criticalSpeed): code = .criticalSpeedHigher
            case (.clearlyLower, .criticalSpeed): code = .criticalSpeedLower
            }
            var values = ["before": String(a.before), "during": String(a.during),
                          "observationsBefore": String(a.observationsBefore),
                          "observationsDuring": String(a.observationsDuring)]
            if let s = a.suggestion { values["suggested"] = String(s.value) }
            out.append(.init(code: code, goalId: nil, parameter: a.parameter, qualifier: a.qualifier, values: values))
        }
        return out
    }
}
