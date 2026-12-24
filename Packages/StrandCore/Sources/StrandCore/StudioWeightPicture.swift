import Foundation
import StrandAnalytics
import StrandTraining

// StudioWeightPicture.swift — the weight plan as the Studio shows it (round-2 plan C.P3.2, S49): when the target
// is reached at the pace in use, the week the loss slows, the hold after the goal, and training's share of the weekly
// deficit. Computed when read, from the weight page's own target and rate, so the Studio and the weight page cannot
// name two different plans.
//
// Analysis migration required: no.

public struct StudioWeightPicture: Equatable, Sendable {
    /// The weekly forecast, middle line and band, from the start.
    public let forecast: DietForecast.Forecast
    /// Weeks until the target, earliest and latest across the band; nil when it is not reached within two years.
    public let goalWeeks: ClosedRange<Int>?
    /// The first week whose loss is under half the first four weeks' mean (`StudioNutrition.plateauWeek`).
    public let plateauWeek: Int?
    /// The week from which the plan holds the weight, the earliest week the target is reached.
    public let holdFromWeek: Int?
    /// Training's net energy as a share of the weekly deficit, ±30 %; nil without a diet plan or without a deficit.
    public let trainingShare: ClosedRange<Double>?

    /// Weeks the forecast looks ahead.
    public static let horizonWeeks = 104
    /// The share is shown as a band: METs and the wearer's own effort vary by about this much (NOOP).
    public static let shareSpread = 0.3

    /// METs per kind of session (Herrmann 2024, the 2024 Adult Compendium of Physical Activities, typical moderate
    /// entries): running about 8, cycling about 7, brisk walking about 4.3, hiking 6, swimming and rowing 7, interval
    /// work 8, strength 3.5, mobility 2.3, any other sport 5.
    public static func met(_ family: PlannedDay.Family) -> Double {
        switch family {
        case .running, .hiit: return 8
        case .cycling, .swimming, .rowing: return 7
        case .walking: return 4.3
        case .hiking: return 6
        case .strength: return 3.5
        case .mobility: return 2.3
        case .other: return 5
        }
    }

    /// Net kcal of a week of sessions beyond resting: (MET − 1) × kg × hours.
    public static func netKcal(_ week: [StudioSession], weightKg: Double) -> Double {
        week.reduce(0) { $0 + (met($1.family) - 1) * weightKg * Double($1.minutes) / 60 }
    }

    /// The picture from the trend weight, the target and the pace in use (kg a week, negative when losing). The pace
    /// becomes a daily energy gap the forecast runs with the burn that shrinks as weight goes (`DietForecast`), so
    /// the slowing is the forecast's own. Nil without a pace toward the target.
    public static func make(startKg: Double, targetKg: Double, rateKgPerWeek: Double?, week: [StudioSession],
                            hasDietPlan: Bool, kcalPerKg: Double = DietTargets.defaultKcalPerKg) -> StudioWeightPicture? {
        guard let rate = rateKgPerWeek, rate.isFinite, startKg > 0, targetKg > 0,
              (targetKg < startKg && rate < 0) || (targetKg > startKg && rate > 0) else { return nil }
        // Only the gap between intake and burn moves the forecast, so the burn can stand at zero.
        let gapPerDay = rate * kcalPerKg / 7
        let forecast = DietForecast.project(startKg: startKg, goalKg: targetKg, intakeKcal: gapPerDay, burnKcal: 0,
                                            kcalPerKg: kcalPerKg, weeks: horizonWeeks)
        let plateau = targetKg < startKg
            ? StudioNutrition.plateauWeek(weekly: forecast.weeks.map(\.midKg), targetKg: targetKg) : nil
        var share: ClosedRange<Double>?
        let deficit = -rate * kcalPerKg
        if hasDietPlan, deficit > 0 {
            let s = netKcal(week, weightKg: startKg) / deficit
            if s > 0 { share = max(0, s * (1 - shareSpread))...min(1, s * (1 + shareSpread)) }
        }
        return StudioWeightPicture(forecast: forecast, goalWeeks: forecast.goalWeeks, plateauWeek: plateau,
                                   holdFromWeek: forecast.goalWeeks?.lowerBound, trainingShare: share)
    }
}
