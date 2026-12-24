import Foundation
import StrandAnalytics
import StrandTraining

/// What the coach makes of a wearer's message about themselves for the strength planner (item 12 of the 2026-12-08
/// plan, K1 to K7): the planner's answers in a fixed form, the exercises the wearer wants or does not want, and the
/// points where the coach recommends otherwise and why. The coach never builds the plan; the core builds it from
/// this, under the same safety layer as every plan.
///
/// The wearer's wish wins: every critique starts on "my wish" and the wearer can switch one to the coach's
/// recommendation. Safety is not a wish: the builder's limits (`PlanSafety`) hold whatever was chosen. Health
/// answers and spared body parts only prefill the health and body cards; the wearer confirms them there.
///
/// Stored as JSON under `storageKey` until the planner reads it, on both platforms, like the diet plan's change.
///
/// Analysis migration required: no. Planning input, nothing derived.
public struct PlanCoachBrief: Codable, Equatable, Sendable {

    public enum Lever: String, Codable, CaseIterable, Sendable {
        case goal, days, minutes, place, experience, emphasis, focus, exercise
    }

    /// One point where the coach recommends something other than the wearer's wish.
    public struct Critique: Codable, Equatable, Sendable, Identifiable {
        public var id: String { "\(lever.rawValue):\(wishValue ?? wish)" }
        public var lever: Lever
        /// The wish and the recommendation in words, for the card.
        public var wish: String
        public var recommendation: String
        public var why: String
        /// The values the builder reads for each side (a lever's raw value, a number, an exercise name).
        public var wishValue: String?
        public var recommendedValue: String?
    }

    public struct Wish: Codable, Equatable, Sendable {
        /// An exercise name or catalogue id as the wearer said it.
        public var exercise: String
        public var avoid: Bool
    }

    /// Health information the message mentioned. Only ever a suggestion for the health card.
    public struct Health: Codable, Equatable, Sendable {
        public var warningSigns: [String]?
        public var lifeState: String?
        public var knownCondition: Bool?
        public var pulseMedication: Bool?
    }

    public var goal: PlanIntent.Goal?
    public var daysPerWeek: Int?
    public var minutes: Int?
    public var place: PlanIntent.Place?
    public var experience: TrainingExperience?
    public var emphasis: TrainingEmphasis?
    public var focus: [TrainingBodyRegion]
    public var spare: [BodyCare.Part]
    public var health: Health?
    public var wishes: [Wish]
    public var critiques: [Critique]
    public var rationale: String?
    /// The wearer's own message, kept with the plan on the device (K5).
    public var message: String?

    public static let storageKey = "training.planner.coachBrief"
    public static let maxCritiques = 6

    public init(goal: PlanIntent.Goal? = nil, daysPerWeek: Int? = nil, minutes: Int? = nil,
                place: PlanIntent.Place? = nil, experience: TrainingExperience? = nil,
                emphasis: TrainingEmphasis? = nil, focus: [TrainingBodyRegion] = [], spare: [BodyCare.Part] = [],
                health: Health? = nil, wishes: [Wish] = [], critiques: [Critique] = [], rationale: String? = nil,
                message: String? = nil) {
        self.goal = goal; self.daysPerWeek = daysPerWeek; self.minutes = minutes; self.place = place
        self.experience = experience; self.emphasis = emphasis; self.focus = focus; self.spare = spare
        self.health = health; self.wishes = wishes; self.critiques = critiques; self.rationale = rationale
        self.message = message
    }

    // MARK: From the coach's tool call

    /// Reads the coach's tool input (snake_case, the schema in `toolSchema`). Unknown values are dropped rather than
    /// guessed; a brief with nothing the planner can use is nil.
    public static func parse(_ input: [String: Any], message: String?) -> PlanCoachBrief? {
        func string(_ key: String) -> String? { (input[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func int(_ key: String) -> Int? { (input[key] as? NSNumber)?.intValue ?? (input[key] as? Int) }
        var brief = PlanCoachBrief(message: message)
        brief.goal = string("goal").flatMap(PlanIntent.Goal.init(rawValue:))
        brief.daysPerWeek = int("days_per_week").map { min(6, max(1, $0)) }
        brief.minutes = int("minutes").map { min(120, max(15, $0)) }
        brief.place = string("place").flatMap(PlanIntent.Place.init(rawValue:))
        brief.experience = string("experience").flatMap(TrainingExperience.init(rawValue:))
        brief.emphasis = string("emphasis").flatMap(TrainingEmphasis.init(rawValue:))
        brief.focus = (input["focus"] as? [String] ?? []).compactMap(TrainingBodyRegion.init(rawValue:))
        brief.spare = (input["spare"] as? [String] ?? []).compactMap(BodyCare.Part.init(rawValue:))
        if let h = input["health"] as? [String: Any] {
            let health = Health(
                warningSigns: (h["warning_signs"] as? [String])?.filter { TrainingSafety.WarningSign(rawValue: $0) != nil },
                lifeState: (h["life_state"] as? String).flatMap { TrainingSafety.LifeState(rawValue: $0)?.rawValue },
                knownCondition: h["known_condition"] as? Bool, pulseMedication: h["pulse_medication"] as? Bool)
            if health != Health() { brief.health = health }
        }
        brief.wishes = (input["wishes"] as? [[String: Any]] ?? []).compactMap { w in
            guard let exercise = (w["exercise"] as? String)?.trimmingCharacters(in: .whitespaces), !exercise.isEmpty
            else { return nil }
            return Wish(exercise: exercise, avoid: w["avoid"] as? Bool ?? false)
        }
        brief.critiques = (input["critiques"] as? [[String: Any]] ?? []).compactMap { c in
            guard let lever = (c["lever"] as? String).flatMap(Lever.init(rawValue:)),
                  let wish = c["wish"] as? String, let recommendation = c["recommendation"] as? String,
                  let why = c["why"] as? String else { return nil }
            return Critique(lever: lever, wish: wish, recommendation: recommendation, why: why,
                            wishValue: c["wish_value"] as? String, recommendedValue: c["recommended_value"] as? String)
        }.prefix(maxCritiques).map { $0 }
        brief.rationale = string("rationale")
        return brief.isEmpty ? nil : brief
    }

    var isEmpty: Bool {
        goal == nil && daysPerWeek == nil && minutes == nil && place == nil && experience == nil && emphasis == nil
            && focus.isEmpty && spare.isEmpty && health == nil && wishes.isEmpty && critiques.isEmpty
    }

    // MARK: Into the planner

    /// The request the board builds from: the wearer's base answers, then the brief, then each critique the wearer
    /// switched to the coach's recommendation (`recommended`, critique ids). The safety limits stay the caller's.
    public func request(over base: PlanRequest, library: [TrainingExercise],
                        recommended: Set<String> = []) -> PlanRequest {
        var r = base
        if let daysPerWeek { r.daysPerWeek = daysPerWeek }
        if let minutes { r.minutesPerSession = minutes }
        if let experience { r.experience = experience }
        if let emphasis { r.emphasis = emphasis } else if let goal { r.emphasis = PlanIntent.emphasis(for: goal) }
        if !focus.isEmpty { r.focus = focus }
        if goal != nil || place != nil {
            var intent = r.intent ?? PlanIntent(goal: goal ?? .healthy)
            if let goal { intent.goal = goal }
            if let place { intent.place = place }
            r.intent = intent
        }
        var include: [String] = wishes.filter { !$0.avoid }.map(\.exercise)
        var avoid: [String] = wishes.filter(\.avoid).map(\.exercise)
        for critique in critiques where recommended.contains(critique.id) {
            apply(critique, to: &r, include: &include, avoid: &avoid)
        }
        let byKey = Self.resolve(include, in: library)
        var counts: [TrainingMovementPattern: Int] = [:]
        r.pins = byKey.compactMap { exercise in
            guard let pattern = TrainingMuscleProjection.anatomy(for: exercise)?.movementPattern else { return nil }
            let occurrence = counts[pattern, default: 0]
            counts[pattern] = occurrence + 1
            return PlanPin(pattern: pattern, occurrence: occurrence, exerciseId: exercise.id)
        } + r.pins.filter { pin in !byKey.contains { TrainingMuscleProjection.anatomy(for: $0)?.movementPattern == pin.pattern } }
        r.avoided.formUnion(Self.resolve(avoid, in: library).map { ExerciseIdentity.key($0) })
        return r
    }

    /// A recommendation the wearer took, applied over the wish.
    func apply(_ critique: Critique, to r: inout PlanRequest, include: inout [String], avoid: inout [String]) {
        let value = critique.recommendedValue
        switch critique.lever {
        case .goal:
            if let goal = value.flatMap(PlanIntent.Goal.init(rawValue:)) {
                var intent = r.intent ?? PlanIntent(goal: goal)
                intent.goal = goal
                r.intent = intent
                r.emphasis = PlanIntent.emphasis(for: goal)
            }
        case .days: if let n = value.flatMap(Int.init) { r.daysPerWeek = min(6, max(1, n)) }
        case .minutes: if let n = value.flatMap(Int.init) { r.minutesPerSession = min(120, max(15, n)) }
        case .place:
            if let place = value.flatMap(PlanIntent.Place.init(rawValue:)) {
                var intent = r.intent ?? PlanIntent(goal: .healthy)
                intent.place = place
                r.intent = intent
            }
        case .experience: if let e = value.flatMap(TrainingExperience.init(rawValue:)) { r.experience = e }
        case .emphasis: if let e = value.flatMap(TrainingEmphasis.init(rawValue:)) { r.emphasis = e }
        case .focus:
            r.focus = (value ?? "").split(separator: ",").compactMap {
                TrainingBodyRegion(rawValue: $0.trimmingCharacters(in: .whitespaces))
            }
        case .exercise:
            if let wished = critique.wishValue {
                include.removeAll { ExerciseIdentity.folded($0) == ExerciseIdentity.folded(wished) }
                avoid.append(wished)
            }
            if let other = value, !other.isEmpty, other != "none" { include.append(other) }
        }
    }

    /// The library entries the names point at: the catalogue id itself, else the same title, else the one title
    /// that contains the name. One entry per exercise (`ExerciseIdentity.distinct`); a name matching nothing or
    /// several titles is left out rather than guessed.
    static func resolve(_ names: [String], in library: [TrainingExercise]) -> [TrainingExercise] {
        let distinct = ExerciseIdentity.distinct(library)
        return names.compactMap { name in
            if let exact = distinct.first(where: { $0.id == name }) { return exact }
            let folded = ExerciseIdentity.folded(name)
            guard !folded.isEmpty else { return nil }
            if let same = distinct.first(where: { ExerciseIdentity.folded($0.title) == folded }) { return same }
            let containing = distinct.filter { ExerciseIdentity.folded($0.title).contains(folded) }
            return containing.count == 1 ? containing[0] : nil
        }
    }

    /// The health card's answers with the brief's suggestions laid over the empty ones, for the wearer to confirm;
    /// nil when the brief suggests nothing new. Never clears an answer the wearer gave.
    public func healthSuggestion(over settings: TrainingSafety.Settings, today: String) -> TrainingSafety.Settings? {
        guard let health else { return nil }
        var out = settings
        let signs = (health.warningSigns ?? []).compactMap(TrainingSafety.WarningSign.init(rawValue:))
        for sign in signs where !out.warningSigns.contains(sign) {
            out.warningSigns.append(sign)
            out.warningSince = out.warningSince ?? today
        }
        if out.lifeState == .none, let state = health.lifeState.flatMap(TrainingSafety.LifeState.init(rawValue:)),
           state != .none {
            out.lifeState = state
            out.lifeStateSince = today
        }
        if out.knownCondition == nil { out.knownCondition = health.knownCondition }
        if out.pulseMedication == nil { out.pulseMedication = health.pulseMedication }
        return out == settings ? nil : out
    }

    // MARK: Storage

    public func encoded() -> String? {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }

    public static func decode(_ raw: String?) -> PlanCoachBrief? {
        guard let data = raw?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PlanCoachBrief.self, from: data)
    }
}
