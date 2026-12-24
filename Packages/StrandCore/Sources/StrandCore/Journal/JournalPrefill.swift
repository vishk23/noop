import Foundation
import WhoopStore

// JournalPrefill.swift — what the journal suggests for a day before the wearer answers.
//
// Order: measured data (or an answer derived from times) first, then the wearer's own answer from yesterday,
// then nothing. A behaviour the wearer set to "no unless I say so" suggests no instead of yesterday's answer, so the
// day after a yes is not offered a yes again. A suggestion is shown marked and is not an answer: a suggestion from yesterday counts only
// once the wearer confirms or changes it (it is then stored as an event with `prefillOrigin`), so a day
// nobody looked at stays unknown instead of becoming a copy of the day before. Measured data is stored as
// data and counts without a confirmation. The three feeling scales are never suggested: a suggested feeling
// pulls the wearer's own rating towards it.
//
// Analysis migration required: no. Suggestions are not answers and feed nothing derived.

public enum JournalPrefill {

    /// How far back the wearer may still fill in a day. Older days stay unknown: an answer remembered a week
    /// later is mostly a guess.
    public static let backfillDays = 3
    /// A daily behaviour confirmed unchanged from yesterday this many days in a row gets one "still true?".
    public static let stillTrueAfterDays = 14

    /// One behaviour the journal asks about.
    public struct Item: Equatable, Sendable {
        public let id: String
        public let isFeeling: Bool
        public let section: JournalSection
        /// The wearer set it to "no unless I say so" (`autoMissingIsNo`): an unanswered day suggests no.
        public let defaultNo: Bool

        public init(id: String, isFeeling: Bool, section: JournalSection, defaultNo: Bool = false) {
            self.id = id
            self.isFeeling = isFeeling
            self.section = section
            self.defaultNo = defaultNo
        }

        /// The catalogue behaviour with the wearer's section, or a non-feeling own behaviour.
        public init(id: String, sectionOverride: JournalSection? = nil) {
            let def = JournalBehaviourCatalog.behaviour(id)
            self.init(id: id, isFeeling: def?.isFeeling ?? false, section: sectionOverride ?? def?.section ?? .daily)
        }
    }

    public enum Basis: String, Sendable {
        /// Measured by a source; already counts.
        case measured
        /// Worked out from times; already counts.
        case derived
        /// The wearer's answer from yesterday; counts only once confirmed.
        case yesterday
        /// No, because the wearer set the behaviour to "no unless I say so". Analysis already reads the
        /// unanswered day as no (`JournalObservations.fillMissing`); confirming stores it as the wearer's answer.
        case usual
    }

    public struct Suggestion: Equatable, Sendable {
        public let id: String
        public let basis: Basis
        public let answer: Bool
        public let amount: Double?
        public let unit: String?
        /// Minutes after the day's midnight of yesterday's first time, to place today's at the same time.
        public let minuteOfDay: Int?
    }

    public struct DayPlan: Equatable, Sendable {
        /// Behaviours the wearer (or an import) already answered for the day.
        public var answered: [String: JournalObservation]
        /// Suggestions for the behaviours nobody answered yet.
        public var suggestions: [String: Suggestion]
        /// Daily behaviours confirmed unchanged from yesterday for `stillTrueAfterDays` days.
        public var askStillTrue: Set<String>
    }

    /// Whether `day` can still be filled in on `today` (both day keys).
    public static func canFillIn(day: String, today: String) -> Bool {
        guard day <= today, let d = StoreReader.localDay(fromKey: day), let t = StoreReader.localDay(fromKey: today),
              let back = Calendar(identifier: .gregorian).dateComponents([.day], from: d, to: t).day else { return false }
        return back <= backfillDays
    }

    /// The plan for one day.
    ///
    /// - Parameters:
    ///   - today: the day's observations by behaviour id.
    ///   - yesterday: the day before's observations by behaviour id.
    ///   - recent: earlier days' observations, newest first, starting with the day before.
    public static func plan(day: String, items: [Item], today: [String: JournalObservation],
                            yesterday: [String: JournalObservation], recent: [[String: JournalObservation]] = [])
        -> DayPlan {
        var plan = DayPlan(answered: [:], suggestions: [:], askStillTrue: [])
        let dayStart = StoreReader.localDay(fromKey: day)
        let midnight = dayStart.map { Int($0.timeIntervalSince1970) }
        let yesterdayMidnight = dayStart
            .flatMap { Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: $0) }
            .map { Int($0.timeIntervalSince1970) }
        for item in items {
            if let own = today[item.id], isGiven(own) {
                plan.answered[item.id] = own
            } else if !item.isFeeling, let data = today[item.id], let answer = data.answer {
                plan.suggestions[item.id] = Suggestion(id: item.id, basis: data.provenance == .derived ? .derived : .measured,
                                                       answer: answer, amount: data.amount, unit: data.unit,
                                                       minuteOfDay: minute(data.firstTs, since: midnight))
            } else if !item.isFeeling, item.defaultNo {
                plan.suggestions[item.id] = Suggestion(id: item.id, basis: .usual, answer: false, amount: nil, unit: nil,
                                                       minuteOfDay: nil)
            } else if !item.isFeeling, let before = yesterday[item.id], isGiven(before), let answer = before.answer {
                plan.suggestions[item.id] = Suggestion(id: item.id, basis: .yesterday, answer: answer,
                                                       amount: before.amount, unit: before.unit,
                                                       minuteOfDay: minute(before.firstTs, since: yesterdayMidnight))
            }
            if item.section == .daily, !item.isFeeling, !item.defaultNo, recent.count >= stillTrueAfterDays,
               recent.prefix(stillTrueAfterDays).allSatisfy({ $0[item.id]?.prefillOrigin == .yesterday }) {
                plan.askStillTrue.insert(item.id)
            }
        }
        return plan
    }

    /// An answer someone gave, as opposed to one a source measured or the journal worked out.
    static func isGiven(_ observation: JournalObservation) -> Bool {
        switch observation.provenance {
        case .wearer, .legacyNative, .imported: return true
        case .measured, .derived: return false
        }
    }

    static func minute(_ ts: Int?, since midnight: Int?) -> Int? {
        guard let ts, let midnight else { return nil }
        let minutes = (ts - midnight) / 60
        return (0..<(36 * 60)).contains(minutes) ? minutes : nil
    }
}
