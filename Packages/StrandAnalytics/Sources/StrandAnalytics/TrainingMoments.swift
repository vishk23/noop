import Foundation

// MARK: - Moments worth celebrating (Training Load plan §9.7, "Momente zum Feiern")
//
// Real progress is celebrated, a missed session never counted (§9.2 rule 5, Q17). Each moment is celebrated once:
// the detectors record it in one ledger, and a surface shows the moments recorded today. Nothing here is a streak
// that can be lost. The safety layer can switch celebrations off (`TrainingSafety.Constraints.noCelebrations`,
// RED-S): then nothing is recorded, so nothing is celebrated later either.
//
// The catalogue in this release: the first session, the first week that met "enough?", the return after a break,
// the next step of the walking or running plan, and the plan's last step reached. Bests, "the same walk at a lower
// pulse" and the block's end join with the planners that measure them.

public enum TrainingMoments {

    public enum Kind: String, Codable, CaseIterable, Sendable {
        case firstSession
        case firstEnoughWeek
        case comeback
        case walkStepUp
        case runStepUp
        case walkPlanDone
        case runPlanDone
    }

    /// One celebrated moment.
    public struct Moment: Codable, Equatable, Sendable {
        /// Unique: a moment with the same key is never celebrated twice.
        public let key: String
        public let kind: Kind
        /// The day it was celebrated.
        public let day: String
        /// The step reached, for a step up (1-based, as shown), and the plan's number of steps.
        public let step: Int?
        public let of: Int?

        public init(key: String, kind: Kind, day: String, step: Int? = nil, of: Int? = nil) {
            self.key = key; self.kind = kind; self.day = day; self.step = step; self.of = of
        }
    }

    /// The ledger, under one setting on both platforms.
    public static let ledgerKey = "training.moments"
    /// Moments kept in the ledger; older ones only stop repeats of one-off moments, which their keys still do.
    static let ledgerLimit = 200

    // MARK: Detectors

    /// The moments the guidance read can see. `firstEverDay` is the first day of any training the store holds
    /// (both lanes' history start), so the first session is the wearer's first ever, not the first of a window.
    /// `weeks` are the read's "enough?" weeks, oldest first: the first met week is celebrated only when it is the
    /// latest complete week and no earlier one met the target, so an old habit is not celebrated as new.
    public static func detect(firstEverDay: String?, trainedToday: Bool, weeks: [(start: String, met: Bool,
                                                                                  complete: Bool)],
                              comeback: TrainingComeback.Reading, today: String) -> [Moment] {
        var out: [Moment] = []
        if trainedToday, firstEverDay == nil || firstEverDay == today {
            out.append(Moment(key: "firstSession", kind: .firstSession, day: today))
        }
        let complete = weeks.filter(\.complete)
        if let latest = complete.last, latest.met, complete.dropLast().allSatisfy({ !$0.met }) {
            out.append(Moment(key: "firstEnoughWeek", kind: .firstEnoughWeek, day: today))
        }
        if let back = comeback.returnedOn, back == today {
            out.append(Moment(key: "comeback:\(back)", kind: .comeback, day: today))
        }
        return out
    }

    /// A walking or running plan reached a new step (or its last one).
    public static func stepMoment(kind: String, step: Int, of count: Int, today: String) -> Moment? {
        guard count > 0 else { return nil }
        let walk = kind == "walk"
        if step >= count - 1 {
            return Moment(key: "\(kind)PlanDone", kind: walk ? .walkPlanDone : .runPlanDone, day: today,
                          step: count, of: count)
        }
        guard step > 0 else { return nil }
        return Moment(key: "\(kind)Step:\(step)", kind: walk ? .walkStepUp : .runStepUp, day: today,
                      step: step + 1, of: count)
    }

    // MARK: Ledger

    public static func ledger(_ defaults: UserDefaults = .standard) -> [Moment] {
        guard let text = defaults.string(forKey: ledgerKey), let data = text.data(using: .utf8),
              let moments = try? JSONDecoder().decode([Moment].self, from: data) else { return [] }
        return moments
    }

    /// Records the moments not celebrated before and returns them. With `suppressed` (the safety layer) nothing is
    /// recorded.
    @discardableResult
    public static func record(_ moments: [Moment], suppressed: Bool,
                              defaults: UserDefaults = .standard) -> [Moment] {
        guard !suppressed, !moments.isEmpty else { return [] }
        var current = ledger(defaults)
        let known = Set(current.map(\.key))
        let new = moments.filter { !known.contains($0.key) }
        guard !new.isEmpty else { return [] }
        current.append(contentsOf: new)
        if current.count > ledgerLimit { current.removeFirst(current.count - ledgerLimit) }
        if let data = try? JSONEncoder().encode(current), let text = String(data: data, encoding: .utf8) {
            defaults.set(text, forKey: ledgerKey)
        }
        return new
    }

    /// The moments celebrated today, newest last: what a surface shows.
    public static func today(_ today: String, defaults: UserDefaults = .standard) -> [Moment] {
        ledger(defaults).filter { $0.day == today }
    }
}
