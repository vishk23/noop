import Foundation

/// The guided way into a strength plan (strength planner, 2026-12-07): at most six cards, only the ones the app cannot
/// answer from what it already knows, and the point from which the plan itself is on screen and every answer
/// rebuilds it live. Both platforms walk the same path, so this decides it and the screens only draw it.
///
/// The cards: the goal, the week (days and minutes), the place and its equipment, the body (sore spots and wanted
/// regions), the health check (the safety layer's own questions) and the eating goal. The goal and the body are
/// always asked: they are what the plan is for. The rest is skipped when the answer is already known, and stays
/// reachable as a lever on the board.
///
/// Analysis migration required: no. A path through questions, nothing stored.
public enum PlanIntake {

    public enum Card: String, Codable, CaseIterable, Sendable {
        case goal, week, place, body, health, nutrition
    }

    /// What the app already knows before the first card.
    public struct Known: Equatable, Sendable {
        /// The experience the log suggests (`ExperienceCheck`), nil without a regular week.
        public var experience: ExperienceCheck.Suggestion?
        /// Sessions a week the wearer usually manages lately (`typicalDays`), nil without enough weeks.
        public var typicalDays: Int?
        /// A saved equipment selection for at least one place (`EquipmentProfiles`) or in the library setting.
        public var equipmentKnown: Bool
        /// The safety layer's questions were answered before.
        public var healthAnswered: Bool
        /// An eating plan already exists; its goal is changed on the food page, not here.
        public var hasEatingPlan: Bool

        public init(experience: ExperienceCheck.Suggestion? = nil, typicalDays: Int? = nil,
                    equipmentKnown: Bool = false, healthAnswered: Bool = false, hasEatingPlan: Bool = false) {
            self.experience = experience; self.typicalDays = typicalDays; self.equipmentKnown = equipmentKnown
            self.healthAnswered = healthAnswered; self.hasEatingPlan = hasEatingPlan
        }
    }

    /// The answers the cards start from.
    public struct Prefill: Equatable, Sendable {
        public var daysPerWeek: Int
        public var minutes: Int
        public var experience: TrainingExperience
    }

    public struct Path: Equatable, Sendable {
        public let cards: [Card]
        /// How many cards are answered before the plan shows beside them. Zero when the app knows enough to build
        /// a plan worth looking at straight away; otherwise after the goal and the place, since a plan without
        /// either would be a guess that the next answer throws away.
        public let planVisibleAfter: Int
        public let prefill: Prefill
        /// The goal card also asks how long the wearer has trained: the log says nothing yet (someone new to NOOP
        /// who has trained for years would otherwise get a beginner's plan in the simple mode, where experience is
        /// no lever).
        public var asksExperience: Bool = false
    }

    /// The path for a plan of the wearer's own, or for a ready-made programme (`fromTemplate`), which brings its
    /// own days: its week card is left out.
    public static func path(_ known: Known, fromTemplate: Bool = false) -> Path {
        var cards: [Card] = fromTemplate ? [.goal] : [.goal, .week]
        if !known.equipmentKnown { cards.append(.place) }
        cards.append(.body)
        if !known.healthAnswered { cards.append(.health) }
        if !known.hasEatingPlan { cards.append(.nutrition) }
        let enough = known.experience != nil && known.equipmentKnown
        let after: Int
        if enough {
            after = 0
        } else {
            let place = cards.firstIndex(of: .place) ?? cards.firstIndex(of: .goal) ?? 0
            after = place + 1
        }
        let prefill = Prefill(daysPerWeek: min(6, max(2, known.typicalDays ?? 3)), minutes: 60,
                              experience: known.experience?.experience ?? .beginner)
        var path = Path(cards: cards, planVisibleAfter: after, prefill: prefill)
        path.asksExperience = known.experience == nil
        return path
    }

    /// The sessions a week the wearer usually manages: the median over the weeks with any session in the last eight
    /// full weeks, when at least four of them had one. Fewer than that is not a habit to plan around.
    public static func typicalDays(sessionDays: [String], today: String) -> Int? {
        let thisWeek = PlannedWeek.weekStart(containing: today, weekStart: .monday)
        let earliest = PlannedWeek.addDays(thisWeek, -8 * 7)
        var perWeek: [String: Set<String>] = [:]
        for day in sessionDays where day >= earliest && day < thisWeek {
            perWeek[PlannedWeek.weekStart(containing: day, weekStart: .monday), default: []].insert(day)
        }
        let counts = perWeek.values.map(\.count).sorted()
        guard counts.count >= 4 else { return nil }
        return min(6, max(2, counts[counts.count / 2]))
    }

    /// The equipment a place stands for when the wearer has saved none for it: a gym has everything (no filter), home
    /// is body weight, dumbbells and bands, outside is body weight and a bar. A saved selection for that place
    /// (`EquipmentProfiles`) always wins.
    public static func equipment(for place: PlanIntent.Place, profiles: EquipmentProfiles) -> Set<String> {
        let saved: Set<String>?
        switch place {
        case .gym: saved = profiles.equipment(.gym)
        case .home: saved = profiles.equipment(.home)
        case .outside: saved = profiles.equipment(.away)
        }
        if let saved, !saved.isEmpty { return saved }
        switch place {
        case .gym: return []
        case .home: return ["bodyweight", "dumbbell", "band"]
        case .outside: return ["bodyweight", "pull-up-bar"]
        }
    }

    /// The eating goal the last card offers, or none.
    public enum EatingGoal: String, Codable, CaseIterable, Sendable {
        case lose, maintain, gain, recomp
    }

    /// The eating goal a training goal suggests on that card; the wearer picks freely.
    public static func suggestedEating(for goal: PlanIntent.Goal) -> EatingGoal {
        switch goal {
        case .muscle: return .gain
        case .stronger: return .maintain
        case .healthy, .sport, .everyday: return .maintain
        }
    }

    /// The levers on the board. Simple keeps the four everyone needs; Detailed adds everything the old builder
    /// screen asked, so nothing it could do is lost.
    public enum Lever: String, Codable, CaseIterable, Sendable {
        case days, minutes, goal, place, body
        case experience, emphasis, block, weightStep, ifThen, date
    }

    public static func levers(detailed: Bool, fromTemplate: Bool = false) -> [Lever] {
        // A ready-made programme keeps its shape: the body (which swaps exercises) and the days, which turn it into
        // a plan of the wearer's own (`turnsIntoOwnPlan`).
        if fromTemplate { return [.body, .days] }
        let simple: [Lever] = [.days, .minutes, .goal, .place, .body]
        return detailed ? simple + [.experience, .emphasis, .block, .weightStep, .ifThen, .date] : simple
    }

    /// Whether moving this lever turns a ready-made programme into a plan of the wearer's own. The board says so
    /// before it happens.
    public static func turnsIntoOwnPlan(_ lever: Lever) -> Bool { lever != .body }
}
