import Foundation

/// One thing the wearer said they did. Values are in canonical units (ml, mg, kg, seconds).
public enum UtteranceIntent: Equatable, Sendable {
    case hydration(ml: Double)
    case caffeine(drinkId: String?, mg: Double, count: Int)
    case mood(value: Int)
    case journal(questionId: String, yes: Bool)
    case activityStatus(id: String)
    case weight(kg: Double)
    /// During a strength session: `sets` sets of `reps` at `weightKg` (nil = bodyweight / unchanged).
    case strengthSets(sets: Int, reps: Int, weightKg: Double?)
    case rest(seconds: Int)
}

/// What the reader knows about the wearer's own vocabulary: their drinks, journal questions and statuses,
/// each with the names they may be called by. Supplied by the app from the phone's bundle.
public struct UtteranceContext: Equatable, Sendable {
    public struct Named: Equatable, Sendable {
        public var id: String
        /// Lower-cased names and synonyms in any language.
        public var names: [String]
        /// For drinks: caffeine mg per serving.
        public var mg: Double?
        public init(id: String, names: [String], mg: Double? = nil) {
            self.id = id
            self.names = names
            self.mg = mg
        }
    }

    public var drinks: [Named]
    public var journalQuestions: [Named]
    public var statuses: [Named]
    /// "kg" or "lb": the unit a bare weight number is read in.
    public var weightUnit: String
    /// True inside a strength session, where "3 mal 10" means sets and "90 Sekunden" means rest.
    public var inWorkout: Bool

    public init(drinks: [Named] = [], journalQuestions: [Named] = [], statuses: [Named] = [],
                weightUnit: String = "kg", inWorkout: Bool = false) {
        self.drinks = drinks
        self.journalQuestions = journalQuestions
        self.statuses = statuses
        self.weightUnit = weightUnit
        self.inWorkout = inWorkout
    }
}

/// The reading of one sentence. `confidence` is 0...1; below `UtteranceParse.confirmFloor` the app hands
/// the raw sentence to the phone instead of proposing anything. Every proposal is confirmed by the wearer
/// before it is stored, whatever its confidence.
public struct UtteranceParse: Equatable, Sendable {
    public static let confirmFloor = 0.6
    public var intents: [UtteranceIntent]
    public var confidence: Double
    public init(intents: [UtteranceIntent], confidence: Double) {
        self.intents = intents
        self.confidence = confidence
    }
    public static let none = UtteranceParse(intents: [], confidence: 0)
    public var isUsable: Bool { !intents.isEmpty && confidence >= Self.confirmFloor }
}
