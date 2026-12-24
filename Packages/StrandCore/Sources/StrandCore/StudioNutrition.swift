import Foundation
import StrandTraining
import WhoopStore

// MARK: - Training Studio: nutrition per goal and the weight benefits (round-2 plan C.P3.3, C.P3.4)
//
// Codes and values only; the device writes the sentences. At most one line per session (`sessionLine`), in a fixed
// order, so the plan stays quiet. Nothing here is a promise: the benefit lines say "usually" and the breathing line
// says it is an observation.
//
// Sources:
// - carbohydrate per day by training load: Thomas, Erdman & Burke 2016, ACSM/AND/DC position, Med Sci Sports Exerc
//   48:543 (3-5, 5-7, 6-10, 8-12 g/kg);
// - during exercise: 30-60 g/h from an hour, up to 90 g/h of mixed sugars from about 2.5 h (same position;
//   Jeukendrup 2014);
// - carbohydrate loading: 10-12 g/kg for 36-48 h before a race over 90 min (Burke 2011);
// - protein: little extra muscle above about 1.6 g/kg (Morton 2018, BJSM 52:376, break point 1.62 g/kg);
// - 5 % weight loss improves blood pressure, glucose and lipids measurably (Wing 2011, Diabetes Care 34:1481);
// - knee load about 4 kg per step for each kg lost in adults with knee pain (Messier 2005, Arthritis Rheum 52:2026);
// - 10 % less weight went with about 26 % fewer breathing pauses, observational (Peppard 2000, JAMA 284:3015).
//
// Analysis migration required: no. Computed when read.

public enum StudioNutrition {

    // MARK: Carbohydrate

    /// The daily carbohydrate band in g per kg for a day's training minutes.
    public static func carbRange(trainingMinutes: Int) -> ClosedRange<Double> {
        switch trainingMinutes {
        case ..<45: return 3...5
        case ..<90: return 5...7
        case ..<240: return 6...10
        default: return 8...12
        }
    }

    /// Grams per hour during a session; nil below an hour.
    public static func duringSession(minutes: Int) -> ClosedRange<Int>? {
        if minutes >= 150 { return 30...90 }
        if minutes >= 60 { return 30...60 }
        return nil
    }

    public static let longSessionMinutes = 90
    public static let loadingRaceMinutes = 90
    public static let loadingDays = 2
    public static let loadingGPerKg: ClosedRange<Double> = 10...12

    // MARK: Protein

    /// Above this, more protein adds little muscle.
    public static let proteinPlateauGPerKg = 1.6

    /// Days that reached the protein target among the days with complete logs.
    public static func proteinDays(protein: [String: Double], targetG: Double, completeDays: Set<String>)
        -> (reached: Int, of: Int) {
        guard targetG > 0 else { return (0, 0) }
        let days = completeDays.filter { protein[$0] != nil }
        return (days.filter { (protein[$0] ?? 0) >= targetG * 0.95 }.count, days.count)
    }

    // MARK: One line per session

    public enum SessionLine: Equatable, Sendable {
        /// Eating little while training a lot: the low-energy hint (Mountjoy 2023, IOC REDs).
        case lowEnergy
        /// Race in `days` days, more carbohydrate (g/kg band).
        case raceLoading(days: Int)
        /// The eve of a long session.
        case longTomorrow
        /// Fuel on the way, grams per hour.
        case fuelOnTheWay(ClosedRange<Int>)
        /// A strength day: the protein target.
        case protein
    }

    /// The one line a session gets, in priority order: low energy, race loading, the eve of a long session, fuelling
    /// on the way, protein. Nil when none applies.
    public static func sessionLine(_ session: StudioSession, tomorrow: [StudioSession], raceIn days: Int?,
                                   raceMinutes: Int?, lowEnergy: Bool) -> SessionLine? {
        if lowEnergy { return .lowEnergy }
        if let days, (1...loadingDays).contains(days), (raceMinutes ?? 0) > loadingRaceMinutes {
            return .raceLoading(days: days)
        }
        let endurance: (StudioSession) -> Bool = { if case .endurance = $0.content { return true }; return false }
        if tomorrow.contains(where: { endurance($0) && $0.minutes >= longSessionMinutes }) { return .longTomorrow }
        if endurance(session), let grams = duringSession(minutes: session.minutes) { return .fuelOnTheWay(grams) }
        if session.family == .strength { return .protein }
        return nil
    }

    // MARK: Weight benefits

    public enum Benefit: Equatable, Sendable {
        /// Not yet 5 % less: the weight at which it is reached.
        case fivePercentAt(kg: Double)
        /// 5 % or more less.
        case fivePercentReached
        /// Kilograms less and the knee load spared per step.
        case knees(lostKg: Double, perStepKg: Double)
        /// Only when the wearer chose fewer breathing pauses.
        case breathingPauses
    }

    public static let kneeLoadPerKg = 4.0
    /// Below this much lost, the knee line stays away (rounding noise).
    public static let kneeMinimumKg = 1.0

    /// The benefit lines for a weight-loss goal, from the start weight and the trend weight now.
    public static func benefits(startKg: Double, trendKg: Double, motives: [StudioMotive]) -> [Benefit] {
        guard startKg > 0, trendKg > 0 else { return [] }
        var out: [Benefit] = []
        let five = startKg * 0.95
        out.append(trendKg <= five ? .fivePercentReached : .fivePercentAt(kg: (five * 10).rounded() / 10))
        let lost = startKg - trendKg
        if lost >= kneeMinimumKg {
            let kg = (lost * 10).rounded() / 10
            out.append(.knees(lostKg: kg, perStepKg: (kg * kneeLoadPerKg).rounded()))
        }
        if motives.contains(.breathingPauses) { out.append(.breathingPauses) }
        return out
    }

    // MARK: The weight picture's slowing

    /// The first week, before the goal is reached, whose change is under half the mean change of weeks 1 to 4.
    /// `weekly` holds the forecast middle line, one value per week from the start. Nil without at least five weeks or
    /// without a falling start.
    public static func plateauWeek(weekly: [Double], targetKg: Double?) -> Int? {
        guard weekly.count >= 6 else { return nil }
        let changes = zip(weekly, weekly.dropFirst()).map { $0 - $1 }
        let early = changes.prefix(4).reduce(0, +) / 4
        guard early > 0 else { return nil }
        for (i, change) in changes.enumerated() where i >= 4 {
            if let targetKg, weekly[i] <= targetKg { return nil }
            if change < early / 2 { return i + 1 }
        }
        return nil
    }
}

// MARK: The week's food quality (round-2 plan C.P3.4.6, S50)

extension StudioNutrition {
    /// The health goal's week line: vegetable portions a day over the logged days and the days with whole grains.
    public struct FoodWeek: Equatable, Sendable {
        public let vegetablesPerDay: Double
        /// Days with at least `wholeGrainDayG` of whole grain; nil for forms that count fibre instead (keto, low carb).
        public let wholeGrainDays: Int?
        public let loggedDays: Int
    }

    /// Logged days a week needs before the line speaks.
    public static let foodWeekMinimumDays = 4
    /// NOOP: one serving of whole grain, about 16 g (the US one-ounce-equivalent's whole-grain content).
    public static let wholeGrainDayG = 16.0
    /// Five portions of vegetables a day, the score's full mark (`FoodScore`).
    public static let vegetablePortionsGoal = 5

    /// The line for the seven days ending on `lastDay`, nil with fewer than `foodWeekMinimumDays` logged days.
    public static func foodWeek(entries: [FoodLogEntry], lastDay: String, facts: [String: FoodScore.FoodFacts] = [:],
                                male: Bool?, options: FoodScore.Options = .init()) -> FoodWeek? {
        let first = StudioDay.add(lastDay, -6)
        let week = entries.filter { $0.day >= first && $0.day <= lastDay }
        let days = Set(week.map(\.day))
        guard days.count >= foodWeekMinimumDays else { return nil }
        let result = FoodScore.score(week, days: Double(days.count), facts: facts, male: male, options: options)
        let vegetables = result.parts.first { $0.component == .vegetables }?.amountPerDay ?? 0
        var grainDays: Int?
        if !options.fiberForGrains {
            grainDays = days.filter { day in
                let own = week.filter { $0.day == day }
                let r = FoodScore.score(own, days: 1, facts: facts, male: male, options: options)
                return (r.parts.first { $0.component == .wholeGrains }?.amountPerDay ?? 0) >= wholeGrainDayG
            }.count
        }
        return FoodWeek(vegetablesPerDay: vegetables, wholeGrainDays: grainDays, loggedDays: days.count)
    }
}
