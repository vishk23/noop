#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics

/// What each AgeLess measure is, why it matters and what moves it, in everyday words. Every figure is the one the
/// study behind that measure's curve reports (see `HealthspanEngine`); nothing here is computed.
enum ForgeDriverExplainer {
    struct Picture { let main: String; let accentA: String; let accentB: String }

    static func picture(_ c: HealthspanEngine.Component) -> Picture {
        switch c {
        case .sleepDuration: return Picture(main: "moon.zzz.fill", accentA: "bed.double.fill", accentB: "sparkle")
        case .sleepConsistency: return Picture(main: "clock.fill", accentA: "moon.stars.fill", accentB: "sparkle")
        case .dailySteps: return Picture(main: "figure.walk", accentA: "shoeprints.fill", accentB: "sparkle")
        case .zone13: return Picture(main: "figure.run", accentA: "heart.fill", accentB: "sparkle")
        case .zone45: return Picture(main: "bolt.heart.fill", accentA: "flame.fill", accentB: "sparkle")
        case .strength: return Picture(main: "dumbbell.fill", accentA: "figure.strengthtraining.traditional", accentB: "sparkle")
        case .vo2max: return Picture(main: "lungs.fill", accentA: "wind", accentB: "sparkle")
        case .restingHR: return Picture(main: "heart.fill", accentA: "waveform.path.ecg", accentB: "sparkle")
        case .leanMass: return Picture(main: "figure.arms.open", accentA: "scalemass.fill", accentB: "sparkle")
        }
    }

    static func fact(_ c: HealthspanEngine.Component) -> String {
        switch c {
        case .sleepDuration:
            return String(localized: "Seven to nine hours go with the lowest risk.")
        case .sleepConsistency:
            return String(localized: "Regular sleep times go with lower risk.")
        case .dailySteps:
            return String(localized: "Even 7,800 steps a day count.")
        case .zone13:
            return String(localized: "150 minutes of movement a week are enough.")
        case .zone45:
            return String(localized: "A few hard minutes pay off.")
        case .strength:
            return String(localized: "Two short sessions a week are enough.")
        case .vo2max:
            return String(localized: "Fitness is a strong sign of a long life.")
        case .restingHR:
            return String(localized: "A calm pulse during sleep is a good sign.")
        case .leanMass:
            return String(localized: "Body fat counts, not the number on the scale.")
        }
    }

    static func why(_ c: HealthspanEngine.Component) -> String {
        switch c {
        case .sleepDuration:
            return String(localized: "In a large study, people sleeping 5 hours had about 29 % higher risk of dying early than people sleeping 7.")
        case .sleepConsistency:
            return String(localized: "People with the most regular sleep times had about 30 % lower risk of dying early than the least regular fifth.")
        case .dailySteps:
            return String(localized: "That went with about 45 % lower risk of dying early than the least active quarter. At 10,900 steps it was about 53 %.")
        case .zone13:
            return String(localized: "150 to 300 minutes of steady effort a week went with about 19 % lower risk of dying early.")
        case .zone45:
            return String(localized: "15 minutes a week went with about 18 % lower risk. The lowest risk, about 36 % lower, was around 54 minutes.")
        case .strength:
            return String(localized: "30 to 60 minutes of strength training a week went with 10 to 20 % lower risk of dying early.")
        case .vo2max:
            return String(localized: "VO₂max is how much oxygen your body can use. Every gain of about 3.5 went with roughly 13 % lower risk of dying early.")
        case .restingHR:
            return String(localized: "Every 10 beats per minute higher went with about 9 % higher risk of dying early.")
        case .leanMass:
            return String(localized: "Every 10 percentage points more body fat went with about 11 % higher risk of dying early. Less than recommended earns no extra years here.")
        }
    }

    static func how(_ c: HealthspanEngine.Component) -> String {
        switch c {
        case .sleepDuration:
            return String(localized: "Aim for about 7 hours on average. Going to bed half an hour earlier on most nights is enough to start. More than 9 hours adds nothing.")
        case .sleepConsistency:
            return String(localized: "Get up at about the same time every day, weekends too. Fix the wake-up time first, the bedtime follows by itself.")
        case .dailySteps:
            return String(localized: "A 10-minute walk after a meal is about 1,000 steps. Three of them a day change this number more than you would expect.")
        case .zone13:
            return String(localized: "Brisk walking, easy cycling or swimming all count. About 20 minutes a day reaches the recommendation. Only workouts you logged are counted here.")
        case .zone45:
            return String(localized: "A few short bursts are enough: stairs at speed, or one minute hard and one minute easy, a few rounds. Only workouts you logged are counted here.")
        case .strength:
            return String(localized: "Two short sessions a week with weights, bands or your own body weight. Log them as strength workouts so they count here.")
        case .vo2max:
            return String(localized: "It responds to training. Regular steady cardio plus an occasional hard session is what lifts it, and every point you gain is rewarded on this scale.")
        case .restingHR:
            return String(localized: "Regular cardio lowers it over a few weeks. So do good sleep and less alcohol in the evening.")
        case .leanMass:
            return String(localized: "Strength training and enough protein protect muscle. Slow changes beat crash diets.")
        }
    }

    static func motivation(helping: Bool) -> String {
        helping ? String(localized: "You are already ahead here. Holding this level keeps the years you have taken off.")
                : String(localized: "Small steps count here. Every step toward the green end of the scale takes years off.")
    }
}
#endif
