import Foundation

// MARK: - "Go easy on my knee" (Training Load plan §9.7, Q73)
//
// The wearer can mark a body part to spare, with an end date or until removed. Every planner reads it: the strength
// plan holds the load of exercises that work the muscles around that part (never more than last time), and a marked
// knee, hip or ankle holds the walking and running plans' steps. When sessions hurt twice within two weeks, the app
// suggests having it looked at (Q73). Nothing here diagnoses; it only stops asking for more.

public enum BodyCare {

    public enum Part: String, Codable, CaseIterable, Sendable {
        case knee, hip, ankle, back, shoulder, elbow, wrist, neck

        /// Muscles (the exercise catalogue's ids) whose work loads the part.
        public var muscles: Set<String> {
            switch self {
            case .knee: return ["quadriceps", "hamstrings", "adductors", "abductors", "calves"]
            case .hip: return ["glutes", "hip_flexors", "adductors", "abductors", "hamstrings"]
            case .ankle: return ["calves", "tibialis"]
            case .back: return ["lower_back", "upper_back", "lats", "obliques"]
            case .shoulder: return ["front_delts", "side_delts", "rear_delts", "rotator_cuff", "chest", "upper_chest",
                                    "lower_chest", "upper_traps", "serratus"]
            case .elbow: return ["biceps", "triceps", "forearms"]
            case .wrist: return ["forearms"]
            case .neck: return ["upper_traps", "lower_traps"]
            }
        }

        /// A part walking and running load with every step.
        public var carriesSteps: Bool { self == .knee || self == .hip || self == .ankle }
    }

    /// One marked part and the day it may be loaded again (nil: until removed).
    public struct Mark: Codable, Equatable, Sendable {
        public let part: Part
        public let until: String?
        /// Ask "does it still hurt?" once the end day has passed (a mark the strength planner set). Nil for a mark
        /// the wearer set with their own end date, which simply runs out.
        public let ask: Bool?
        public init(part: Part, until: String?, ask: Bool? = nil) {
            self.part = part; self.until = until; self.ask = ask
        }
    }

    /// How long a part marked on the strength planner's body card is spared before the app asks again.
    public static let plannerDays = 14

    /// The marks after the strength planner's body card: the parts it shows as spared are `parts`. A part already
    /// spared keeps its own mark and end day; a newly marked part is spared for `plannerDays` and asked about after;
    /// a part the card no longer shows is no longer spared.
    public static func marking(_ parts: Set<Part>, in marks: [Mark], today: String) -> [Mark] {
        let current = active(marks, today: today)
        var result = marks.filter { mark in
            !current.contains(mark) || parts.contains(mark.part)
        }
        for part in Part.allCases where parts.contains(part) && !current.contains(where: { $0.part == part }) {
            result = setting(result, Mark(part: part, until: PlannedWeek.addDays(today, plannerDays - 1), ask: true))
        }
        return result
    }

    /// Parts whose planner mark ran out and that wait for "does it still hurt?" (the Updates inbox asks).
    public static func toAsk(_ marks: [Mark], today: String) -> [Part] {
        marks.filter { $0.ask == true && ($0.until.map { $0 < today } ?? false) }.map(\.part)
    }

    /// The answer to "does it still hurt?": yes spares it for another `plannerDays`, no ends the mark.
    public static func answer(_ marks: [Mark], part: Part, stillHurts: Bool, today: String) -> [Mark] {
        guard stillHurts else { return marks.filter { $0.part != part } }
        return setting(marks, Mark(part: part, until: PlannedWeek.addDays(today, plannerDays - 1), ask: true))
    }

    /// The stored setting both platforms keep the marks under.
    public static let settingsKey = "training.bodyCare"

    public static func decode(_ raw: String?) -> [Mark] {
        guard let raw, let data = raw.data(using: .utf8),
              let marks = try? JSONDecoder().decode([Mark].self, from: data) else { return [] }
        return marks
    }

    public static func encode(_ marks: [Mark]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(marks)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// The marks in force on `today` (an end day is the last day spared).
    public static func active(_ marks: [Mark], today: String) -> [Mark] {
        marks.filter { $0.until.map { $0 >= today } ?? true }
    }

    /// Adds or replaces the mark of a part.
    public static func setting(_ marks: [Mark], _ mark: Mark) -> [Mark] {
        marks.filter { $0.part != mark.part } + [mark]
    }

    /// Whether an exercise works a spared part: its primary or a secondary muscle loads it.
    public static func spares(primaryMuscle: String?, secondary: [String], active: [Mark]) -> Bool {
        let muscles = Set([primaryMuscle].compactMap { $0 } + secondary)
        return active.contains { !$0.part.muscles.isDisjoint(with: muscles) }
    }

    /// Whether the walking and running plans hold their step: a spared knee, hip or ankle.
    public static func holdsSteps(_ active: [Mark]) -> Bool { active.contains { $0.part.carriesSteps } }

    /// Sessions marked painful within this many days that suggest having it looked at (Q73).
    public static let painWindowDays = 14
    public static let painSessions = 2

    /// Whether repeated pain suggests having it looked at: `painfulDays` are the days of sessions the wearer marked
    /// painful.
    public static func suggestCheck(painfulDays: [String], today: String) -> Bool {
        let from = PlannedWeek.addDays(today, -(painWindowDays - 1))
        return painfulDays.filter { $0 >= from && $0 <= today }.count >= painSessions
    }
}
