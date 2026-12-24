import Foundation
import StrandAnalytics

/// What matters to the wearer (owner 2026-11-08 and 2026-11-28, onboarding concept): up to three packages, ranked,
/// that set Today up for them in one go. Each package proposes tiles; the onboarding lists them with a sentence
/// each so the wearer can keep or drop every one ("Paket plus Feinschliff"). Shared with the Android core, so both
/// apps propose the same tiles with the same words.
///
/// Analysis migration required: no. Which tiles are placed, nothing derived.
enum OnboardingPackage: String, CaseIterable, Codable, Sendable {
    case sleep, stress, strength, endurance, weightLoss, healthyAging, justMeasure

    /// At most this many packages may be picked.
    static let maxPicked = 3

    var title: String {
        switch self {
        case .sleep: return String(localized: "Sleep better")
        case .stress: return String(localized: "Less stress")
        case .strength: return String(localized: "Get stronger")
        case .endurance: return String(localized: "Build endurance")
        case .weightLoss: return String(localized: "Lose weight")
        case .healthyAging: return String(localized: "Age healthily")
        case .justMeasure: return String(localized: "Just measure")
        }
    }

    var blurb: String {
        switch self {
        case .sleep: return String(localized: "Bedtimes, sleep debt and nights that recover you.")
        case .stress: return String(localized: "See strain building up and calm down in time.")
        case .strength: return String(localized: "Training load, your sessions and the recovery between them.")
        case .endurance: return String(localized: "Hard minutes, VO₂max and a load that grows step by step.")
        case .weightLoss: return String(localized: "Your weight trend, energy and food in one view.")
        case .healthyAging: return String(localized: "Fitness age, VO₂max and a calm resting pulse.")
        case .justMeasure: return String(localized: "The rings and your main values, nothing more.")
        }
    }

    var symbol: String {
        switch self {
        case .sleep: return "moon.stars.fill"
        case .stress: return "leaf.fill"
        case .strength: return "dumbbell.fill"
        case .endurance: return "figure.run"
        case .weightLoss: return "scalemass.fill"
        case .healthyAging: return "heart.fill"
        case .justMeasure: return "waveform.path.ecg"
        }
    }

    /// Its own colour (owner 2026-11-28: "Icons in unterschiedlichen Farben"), named as an
    /// `AppleInspiredColorRole` so both apps resolve it from their own system palette.
    var colorRole: String {
        switch self {
        case .sleep: return "indigo"
        case .stress: return "mint"
        case .strength: return "orange"
        case .endurance: return "green"
        case .weightLoss: return "teal"
        case .healthyAging: return "pink"
        case .justMeasure: return "blue"
        }
    }

    /// The tiles this package proposes, most important first.
    var tiles: [OnboardingTile] {
        switch self {
        case .sleep: return [.lastNight, .tonight, .sleepDebt, .hrv, .rhr]
        case .stress: return [.stress, .hrv, .rhr, .breathe, .respRate]
        case .strength: return [.trainingLoad, .lastWorkout, .nextSession, .rhr, .steps]
        case .endurance: return [.trainingLoad, .hardMinutes, .vo2max, .lastWorkout, .rhr]
        case .weightLoss: return [.weight, .energy, .nutrition, .steps]
        case .healthyAging: return [.fitnessAge, .vo2max, .rhr, .hardMinutes, .steps]
        case .justMeasure: return [.hrv, .rhr, .steps, .sleepTotal, .stress, .weight]
        }
    }

    /// The tiles for the ranked picks: Momentum first, then the first package's tiles ahead of the second's, each
    /// tile once, at most `maxTiles`. No pick proposes the plain set.
    static func tiles(for picked: [OnboardingPackage], maxTiles: Int = 8) -> [OnboardingTile] {
        let ranked = picked.isEmpty ? [.justMeasure] : picked
        var out: [OnboardingTile] = [.momentum]
        // Round by round, so the second package still gets its most important tile when the first has many.
        let longest = ranked.map(\.tiles.count).max() ?? 0
        for index in 0..<longest {
            for package in ranked where index < package.tiles.count {
                let tile = package.tiles[index]
                if !out.contains(tile) { out.append(tile) }
            }
        }
        return Array(out.prefix(maxTiles))
    }
}

/// A tile the onboarding can propose, with what it tells the wearer in one sentence.
enum OnboardingTile: String, CaseIterable, Codable, Sendable {
    case momentum, lastNight, tonight, trainingLoad, lastWorkout, nextSession, energy, nutrition, breathe
    case sleepTotal, sleepDebt, hrv, rhr, stress, respRate, steps, vo2max, hardMinutes, weight, fitnessAge

    /// The Today widget kind it places (`ForgeTodayWidget.Kind` on iOS, `TodayWidget.Kind` on Android).
    var widgetKind: String {
        switch self {
        case .momentum, .lastNight, .tonight, .trainingLoad, .lastWorkout, .nextSession, .energy, .nutrition, .breathe:
            return rawValue
        default: return "measure"
        }
    }

    /// The tile's symbol and colour in the onboarding list, close to how Today draws the tile.
    var symbol: String {
        switch self {
        case .momentum: return "bolt.fill"
        case .lastNight: return "moon.zzz.fill"
        case .tonight: return "bed.double.fill"
        case .trainingLoad: return "chart.bar.fill"
        case .lastWorkout: return "figure.run"
        case .nextSession: return "calendar.badge.clock"
        case .energy: return "flame.fill"
        case .nutrition: return "fork.knife"
        case .breathe: return "wind"
        case .sleepTotal: return "moon.fill"
        case .sleepDebt: return "hourglass"
        case .hrv: return "waveform.path.ecg"
        case .rhr: return "heart.fill"
        case .stress: return "gauge.with.dots.needle.33percent"
        case .respRate: return "lungs.fill"
        case .steps: return "figure.walk"
        case .vo2max: return "bolt.heart.fill"
        case .hardMinutes: return "flame.circle.fill"
        case .weight: return "scalemass.fill"
        case .fitnessAge: return "figure.stand"
        }
    }

    var colorRole: String {
        switch self {
        case .momentum: return "orange"
        case .lastNight, .sleepTotal: return "indigo"
        case .tonight, .sleepDebt: return "purple"
        case .trainingLoad, .energy: return "orange"
        case .lastWorkout, .steps: return "green"
        case .nextSession: return "blue"
        case .nutrition: return "green"
        case .breathe: return "mint"
        case .hrv: return "teal"
        case .rhr, .hardMinutes: return "red"
        case .stress: return "yellow"
        case .respRate: return "cyan"
        case .vo2max: return "pink"
        case .weight: return "teal"
        case .fitnessAge: return "mint"
        }
    }

    /// For a measure: the catalogue key (`TileMeasures.all`).
    var measureKey: String? {
        switch self {
        case .sleepTotal: return "sleep_total_min"
        case .sleepDebt: return "sleep_debt_min"
        case .hrv: return "hrv"
        case .rhr: return "rhr"
        case .stress: return "stress"
        case .respRate: return "resp_rate"
        case .steps: return "steps"
        case .vo2max: return MeasuredVO2.measuredKey
        case .hardMinutes: return "hr_zones45_min"
        case .weight: return "weight"
        case .fitnessAge: return "fitness_age"
        default: return nil
        }
    }

    /// For a measure: the source the tile catalogue names for its key.
    var measureSource: String? {
        guard let key = measureKey else { return nil }
        return TileMeasures.all.first { $0.key == key }?.source
    }

    var title: String {
        switch self {
        case .momentum: return String(localized: "Momentum")
        case .lastNight: return String(localized: "Last night")
        case .tonight: return String(localized: "Tonight")
        case .trainingLoad: return String(localized: "Training load")
        case .lastWorkout: return String(localized: "Latest workout")
        case .nextSession: return String(localized: "Next session")
        case .energy: return String(localized: "Energy")
        case .nutrition: return String(localized: "Nutrition")
        case .breathe: return String(localized: "Breathe")
        case .sleepTotal: return String(localized: "Sleep")
        case .sleepDebt: return String(localized: "Sleep debt")
        case .hrv: return String(localized: "HRV")
        case .rhr: return String(localized: "Resting heart rate")
        case .stress: return String(localized: "Stress")
        case .respRate: return String(localized: "Breathing rate")
        case .steps: return String(localized: "Steps")
        case .vo2max: return String(localized: "VO₂max")
        case .hardMinutes: return String(localized: "Hard minutes")
        case .weight: return String(localized: "Weight")
        case .fitnessAge: return String(localized: "Fitness age")
        }
    }

    /// What the tile tells the wearer, in one sentence.
    var sentence: String {
        switch self {
        case .momentum: return String(localized: "What stands out about you today, in a few rows.")
        case .lastNight: return String(localized: "How long and how well you slept.")
        case .tonight: return String(localized: "When to go to bed for the sleep you need.")
        case .trainingLoad: return String(localized: "How hard your recent weeks were against your usual.")
        case .lastWorkout: return String(localized: "Your last session at a glance.")
        case .nextSession: return String(localized: "The session your plan has next.")
        case .energy: return String(localized: "What you burned today, at rest and on the move.")
        case .nutrition: return String(localized: "What you ate today against your goal.")
        case .breathe: return String(localized: "A calm breathing exercise, one tap away.")
        case .sleepTotal: return String(localized: "Hours slept last night, with the last thirty days.")
        case .sleepDebt: return String(localized: "How much sleep you are short of over the last days.")
        case .hrv: return String(localized: "How relaxed your nervous system is. Higher than usual is good.")
        case .rhr: return String(localized: "Your calm pulse at night. Lower than usual is good.")
        case .stress: return String(localized: "How much strain your body felt through the day.")
        case .respRate: return String(localized: "Breaths per minute at night. A jump can mean an illness is coming.")
        case .steps: return String(localized: "How much you moved today.")
        case .vo2max: return String(localized: "Your endurance fitness, estimated from your heart.")
        case .hardMinutes: return String(localized: "Minutes in your two highest heart zones today.")
        case .weight: return String(localized: "Your weigh-ins and the trend behind them.")
        case .fitnessAge: return String(localized: "How old your body acts, from fitness and resting pulse.")
        }
    }
}

/// What the wearer said matters to them, ranked (`onboarding.priorities`). Read by the guide and later steps that set
/// goals and reminders; kept as the package ids in their order.
enum OnboardingPriorities {
    static let key = "onboarding.priorities"

    static func save(_ picked: [OnboardingPackage], defaults: UserDefaults = .standard) {
        defaults.set(picked.map(\.rawValue).joined(separator: ","), forKey: key)
    }

    static func load(defaults: UserDefaults = .standard) -> [OnboardingPackage] {
        (defaults.string(forKey: key) ?? "").split(separator: ",").compactMap { OnboardingPackage(rawValue: String($0)) }
    }
}
