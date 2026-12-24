import Foundation

// MARK: - The safety layer every planner and the morning advice read
//
// Training Load plan §9.7, Q67 and Q68. Safety limits are not negotiable, also for urgent goals (§9.2 rule 6),
// so they live in one place in the core and every reader takes its constraints from here: the morning advice,
// the strength, running and walking planners, the tests of the fitness profile, celebrations and the diet's
// deficit advice. Nothing here diagnoses anything. It stops pushing, says plainly when a doctor should look,
// and otherwise steps out of the way.
//
// What it reads:
//   - warning signs the wearer reported ("I feel unwell during or after training"): chest pain or pressure,
//     dizziness, palpitations, unusual breathlessness, fainting, a swollen painful calf. Any of them stops advice,
//     progression and tests and shows a doctor note until the wearer says it is cleared (ACSM pre-participation
//     logic: symptoms need medical clearance before moderate or vigorous exercise);
//   - the short health check when a plan is created: a known heart, metabolic or kidney disease, or symptoms,
//     suggest a doctor's clearance first (a note, never a block);
//   - pregnancy and the postpartum period (ACOG CO 804): no progression, no pace targets, no deficit advice, no
//     tests, the warning signs visible; after the birth a note on clearance before returning to running;
//   - under 18: no ambitious tier and no maximal-strength goals;
//   - RED-S: an energy deficit with a lot of training and a late or missing period: no celebrations, no deficit
//     advice, a gentle note to talk to a professional;
//   - heart rate that does not show effort (Q68): a neutral question about medication that changes the pulse. Yes
//     means walking, zones and "push" run on perceived effort and cadence. No medication name is ever stored or
//     shown. A clear gap between the daytime and the night resting pulse only offers that question.

public enum TrainingSafety {

    /// A warning sign the wearer reported during or after training.
    public enum WarningSign: String, Codable, CaseIterable, Sendable {
        case chestPain, dizziness, palpitations, breathlessness, fainting, swollenCalf
    }

    /// A body state that changes what training may ask for.
    public enum LifeState: String, Codable, CaseIterable, Sendable {
        case none, pregnant, postpartum
    }

    /// What the wearer told the app. Stored as one JSON string under `settingsKey` on both platforms.
    public struct Settings: Codable, Equatable, Sendable {
        /// Warning signs reported and not yet cleared, with the day they were first reported.
        public var warningSigns: [WarningSign]
        public var warningSince: String?
        public var lifeState: LifeState
        /// The day pregnancy or the postpartum period was entered, "yyyy-MM-dd".
        public var lifeStateSince: String?
        /// The health check: a known heart, metabolic or kidney disease, or symptoms. Nil when never answered.
        public var knownCondition: Bool?
        /// Q68: medication that changes the pulse. Nil when never answered. No name is ever kept.
        public var pulseMedication: Bool?

        public init(warningSigns: [WarningSign] = [], warningSince: String? = nil, lifeState: LifeState = .none,
                    lifeStateSince: String? = nil, knownCondition: Bool? = nil, pulseMedication: Bool? = nil) {
            self.warningSigns = warningSigns; self.warningSince = warningSince; self.lifeState = lifeState
            self.lifeStateSince = lifeStateSince; self.knownCondition = knownCondition
            self.pulseMedication = pulseMedication
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // Tolerant: a sign or a state a newer build wrote is skipped rather than losing the whole record.
            let raw = (try? c.decode([String].self, forKey: .warningSigns)) ?? []
            warningSigns = raw.compactMap(WarningSign.init(rawValue:))
            warningSince = try? c.decode(String.self, forKey: .warningSince)
            lifeState = (try? c.decode(String.self, forKey: .lifeState)).flatMap(LifeState.init(rawValue:)) ?? .none
            lifeStateSince = try? c.decode(String.self, forKey: .lifeStateSince)
            knownCondition = try? c.decode(Bool.self, forKey: .knownCondition)
            pulseMedication = try? c.decode(Bool.self, forKey: .pulseMedication)
        }

        /// Reports warning signs today. They add to any still open; the first day stays.
        public mutating func report(_ signs: [WarningSign], today: String) {
            guard !signs.isEmpty else { return }
            if warningSigns.isEmpty { warningSince = today }
            for s in signs where !warningSigns.contains(s) { warningSigns.append(s) }
        }

        /// The wearer says the warning signs are cleared (a doctor looked, or they are gone).
        public mutating func clearWarnings() {
            warningSigns = []; warningSince = nil
        }

        public func encoded() -> String {
            (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        }

        public static func decode(_ raw: String?) -> Settings {
            guard let raw, let data = raw.data(using: .utf8),
                  let s = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
            return s
        }
    }

    /// The stored setting both platforms keep the record under.
    public static let settingsKey = "training.safety"

    /// What the rest of the app knows that the layer needs.
    public struct Inputs: Equatable, Sendable {
        /// The wearer's age in years, nil when unknown.
        public var age: Int?
        /// A diet plan that eats below need is running.
        public var inDeficit: Bool
        /// A lane sits well above the wearer's usual, or the week is far over the goal's minutes.
        public var highTrainingVolume: Bool
        /// Cycle tracking says the period is late or missing (past the expected length plus a grace).
        public var periodOverdue: Bool
        /// Median daytime resting pulse minus the night's resting pulse over recent days, bpm; nil when unknown.
        public var restingDayNightGap: Double?

        public init(age: Int? = nil, inDeficit: Bool = false, highTrainingVolume: Bool = false,
                    periodOverdue: Bool = false, restingDayNightGap: Double? = nil) {
            self.age = age; self.inDeficit = inDeficit; self.highTrainingVolume = highTrainingVolume
            self.periodOverdue = periodOverdue; self.restingDayNightGap = restingDayNightGap
        }
    }

    /// Low energy (round-2 plan C.P3.4.5, S50): eating too little for the day's need while the training load sits well
    /// above the wearer's usual. Needs no period, so it reads for every wearer (Mountjoy 2023, IOC REDs consensus,
    /// BJSM 57:1073, covers all sexes). The morning advice, the Studio's weekly offer and its session nutrition line
    /// all read this one rule; with an overdue period on top it is the RED-S constraint below.
    public static func lowEnergy(ateTooLittle: Bool, highTrainingVolume: Bool) -> Bool {
        ateTooLittle && highTrainingVolume
    }

    /// Why a constraint is on, so every surface names the same reason.
    public enum Reason: String, Codable, CaseIterable, Sendable {
        case warningSigns, pregnant, postpartum, underEighteen, energyAvailability, pulseMedication, knownCondition
    }

    /// The constraints every reader applies. All false means nothing is held back.
    public struct Constraints: Codable, Equatable, Sendable {
        /// Warning signs are open: no advice beyond rest, no progression, no tests.
        public var stop = false
        /// No load or weight increases in any planner.
        public var noProgression = false
        /// No pace targets in the running planner.
        public var noPaceTargets = false
        /// The morning advice never says "push".
        public var noPush = false
        /// No advice to eat less, no deficit nudges.
        public var noDeficitAdvice = false
        /// No fitness tests (walking test, sit-to-stand, push-ups).
        public var noTests = false
        /// No goal celebrations.
        public var noCelebrations = false
        /// No ambitious running tier.
        public var noAmbitiousTier = false
        /// No maximal-strength goals.
        public var noMaxStrengthGoals = false
        /// Heart rate does not show effort: walking, zones and "push" run on perceived effort and cadence.
        public var pulseUnreliable = false
        /// Show "talk to a doctor" (warning signs).
        public var doctorNote = false
        /// Suggest a doctor's clearance before starting (health check, or after the birth).
        public var clearanceNote = false
        /// Show the warning signs to watch for (pregnancy and postpartum).
        public var showWarningSigns = false
        /// Show the gentle note to talk to a professional (RED-S).
        public var professionalNote = false
        /// Offer the medication question (Q68): the pulse gap suggests it and it was never answered.
        public var askPulseMedication = false
        public var reasons: [Reason] = []

        public init() {}

        /// Nothing held back and nothing to show.
        public var isClear: Bool { self == Constraints() }
    }

    /// A daytime resting pulse this much above the night's suggests the pulse is raised for another reason
    /// (a stimulant, a thyroid medication) and only offers the medication question. NOOP's own threshold, chosen
    /// to stay well above the usual day-night difference; it decides nothing by itself.
    public static let restingGapForQuestion = 15.0

    /// The constraints for today.
    public static func constraints(_ settings: Settings, _ inputs: Inputs) -> Constraints {
        var c = Constraints()
        func add(_ r: Reason) { if !c.reasons.contains(r) { c.reasons.append(r) } }

        if !settings.warningSigns.isEmpty {
            c.stop = true; c.noProgression = true; c.noPush = true; c.noTests = true; c.noPaceTargets = true
            c.doctorNote = true
            add(.warningSigns)
        }
        switch settings.lifeState {
        case .pregnant:
            c.noProgression = true; c.noPaceTargets = true; c.noPush = true; c.noDeficitAdvice = true
            c.noTests = true; c.noAmbitiousTier = true; c.noMaxStrengthGoals = true; c.showWarningSigns = true
            add(.pregnant)
        case .postpartum:
            c.noProgression = true; c.noPaceTargets = true; c.noPush = true; c.noDeficitAdvice = true
            c.noTests = true; c.noAmbitiousTier = true; c.noMaxStrengthGoals = true; c.showWarningSigns = true
            c.clearanceNote = true
            add(.postpartum)
        case .none:
            break
        }
        if let age = inputs.age, age > 0, age < 18 {
            c.noAmbitiousTier = true; c.noMaxStrengthGoals = true
            add(.underEighteen)
        }
        if inputs.inDeficit && inputs.highTrainingVolume && inputs.periodOverdue {
            c.noCelebrations = true; c.noDeficitAdvice = true; c.noPush = true; c.professionalNote = true
            add(.energyAvailability)
        }
        if settings.pulseMedication == true {
            c.pulseUnreliable = true
            add(.pulseMedication)
        } else if settings.pulseMedication == nil, let gap = inputs.restingDayNightGap, gap >= restingGapForQuestion {
            c.askPulseMedication = true
        }
        if settings.knownCondition == true {
            c.clearanceNote = true
            add(.knownCondition)
        }
        return c
    }
}
