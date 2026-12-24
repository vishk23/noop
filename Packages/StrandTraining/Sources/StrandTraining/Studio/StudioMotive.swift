import Foundation

// MARK: - Training Studio: what the plan should bring the wearer (round-2 plan C.P2.6)
//
// Up to three reasons the wearer picks after the goals, or one in their own words. The weekly line shows one of them,
// rotated by what the wearer opened and kept, never the same one two weeks in a row and each at least every fourth
// week. The history stays on the device. Reasons never steer the plan; they are what the wearer reads.
//
// Sources: tailored messages help a little and a reason of one's own helps more than an imposed one (Noar 2007,
// Psychol Bull 133:673, r = .074; Krebs 2010, Prev Med 51:214, g = .17; Teixeira 2012, IJBNPA 9:78). Repetition
// of the same line wears out, hence the rotation.
//
// Analysis migration required: no. Reasons are the wearer's input.

public enum StudioMotive: String, Codable, CaseIterable, Sendable {
    case stairs, playWithKids, back
    case energy, mood, stress, sleep
    case clothesFit, feelAttractive, confident
    case bloodPressure, knees, breathingPauses, ageLess
    case stronger, faster, race
    case club, friends

    public enum Group: String, CaseIterable, Sendable { case everyday, feeling, body, health, performance, together }

    /// What a reason can be read against, when the app holds it.
    public enum Measure: String, Sendable { case sleepHours, stressScore, ageLess, estimatedMax, criticalSpeed, raceCountdown }

    public static let maxPicked = 3
    public static let maxOwnWhy = 140

    public var group: Group {
        switch self {
        case .stairs, .playWithKids, .back: return .everyday
        case .energy, .mood, .stress, .sleep: return .feeling
        case .clothesFit, .feelAttractive, .confident: return .body
        case .bloodPressure, .knees, .breathingPauses, .ageLess: return .health
        case .stronger, .faster, .race: return .performance
        case .club, .friends: return .together
        }
    }

    /// The measure the weekly line may read; nil for reasons the app cannot see.
    public var measure: Measure? {
        switch self {
        case .sleep: return .sleepHours
        case .stress: return .stressScore
        case .ageLess: return .ageLess
        case .stronger: return .estimatedMax
        case .faster: return .criticalSpeed
        case .race: return .raceCountdown
        default: return nil
        }
    }

    /// The reasons as picked: at most `maxPicked`, each once, in the order given.
    public static func picked(_ motives: [StudioMotive]) -> [StudioMotive] {
        var seen = Set<StudioMotive>()
        return Array(motives.filter { seen.insert($0).inserted }.prefix(maxPicked))
    }

    /// The wearer's own words, trimmed and cut to `maxOwnWhy` characters; nil when empty.
    public static func ownWhy(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return String(t.prefix(maxOwnWhy))
    }
}

/// Which reason the weekly line shows, by what the wearer did with the earlier ones.
public enum StudioMotiveRotation {
    /// One shown week: the reason (nil for the wearer's own words), the week's first day, and whether the wearer
    /// opened the line and kept the plan's week.
    public struct Shown: Codable, Equatable, Sendable {
        public var motive: StudioMotive?
        public var week: String
        public var opened: Bool
        public var kept: Bool
        /// The plan the line was shown for; nil in rows written before plans kept their own history (S47).
        public var planId: String?
        public init(motive: StudioMotive?, week: String, opened: Bool = false, kept: Bool = false,
                    planId: String? = nil) {
            self.motive = motive; self.week = week; self.opened = opened; self.kept = kept; self.planId = planId
        }
    }

    /// One plan's rows: a new plan starts its rotation afresh instead of from another plan's weeks (S47).
    public static func history(of planId: String, in history: [Shown]) -> [Shown] {
        history.filter { $0.planId == planId }
    }

    public static let settingsKey = "studio.motiveHistory"
    /// A reason comes back at least every this many weeks.
    public static let maxGapWeeks = 4
    /// History older than this many weeks is dropped.
    public static let keptWeeks = 26

    /// The reason for the next week. `own` stands in the list as nil when the wearer wrote their own words. Nil
    /// without any reason.
    public static func next(motives: [StudioMotive], hasOwnWhy: Bool, history: [Shown]) -> StudioMotive?? {
        let options: [StudioMotive?] = motives.map { Optional($0) } + (hasOwnWhy ? [nil] : [])
        guard !options.isEmpty else { return nil }
        guard options.count > 1 else { return .some(options[0]) }
        let ordered = history.sorted { $0.week < $1.week }
        let last = ordered.last?.motive
        let lastWasShown = !ordered.isEmpty
        // Weeks since each option was last shown; never shown counts as overdue.
        func since(_ m: StudioMotive?) -> Int {
            guard let i = ordered.lastIndex(where: { $0.motive == m }) else { return Int.max }
            return ordered.count - i
        }
        let candidates = options.filter { !(lastWasShown && $0 == last) }
        if let overdue = candidates.filter({ since($0) >= maxGapWeeks }).max(by: { since($0) < since($1) }) {
            return .some(overdue)
        }
        func score(_ m: StudioMotive?) -> Double {
            let rows = ordered.filter { $0.motive == m }
            let good = rows.filter(\.opened).count + rows.filter(\.kept).count
            return Double(good + 1) / Double(rows.count + 2)
        }
        // Highest score; ties go to the one shown longest ago, then to the wearer's order.
        let best = candidates.enumerated().max { a, b in
            let (sa, sb) = (score(a.element), score(b.element))
            if sa != sb { return sa < sb }
            let (ga, gb) = (since(a.element), since(b.element))
            if ga != gb { return ga < gb }
            return a.offset > b.offset
        }
        guard let best else { return nil }
        let pick: StudioMotive? = best.element
        return .some(pick)
    }

    /// The history with this week's line recorded (or updated), trimmed to `keptWeeks`.
    public static func record(_ shown: Shown, in history: [Shown]) -> [Shown] {
        var own = history.filter { $0.planId == shown.planId && $0.week != shown.week }
        own.append(shown)
        own.sort { $0.week < $1.week }
        // Each plan keeps its last `keptWeeks`; rows of older plans are trimmed with them.
        let others = history.filter { $0.planId != shown.planId }.suffix(keptWeeks)
        return Array(others) + Array(own.suffix(keptWeeks))
    }

    public static func decode(_ raw: String?) -> [Shown] {
        raw.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([Shown].self, from: $0) } ?? []
    }

    public static func encode(_ history: [Shown]) -> String? {
        (try? JSONEncoder().encode(history)).flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// A reason read against the wearer's own data (round-2 plan C.P2.6, S47): this week's value beside the plan's first
/// week, never a promise. The line names a change only when it is larger than the day-to-day noise of the measure.
public struct StudioMotiveReading: Equatable, Sendable {
    public let measure: StudioMotive.Measure
    public let now: Double
    /// The plan's first week, when it differs from this one and held a value.
    public let start: Double?

    /// A week's value needs this many days with a reading (NOOP: under three days a mean says little).
    public static let minimumDays = 3

    /// The smallest change worth a sentence (NOOP): ten minutes of sleep a night, three stress points, 0.2 AgeLess years.
    public static func notable(_ measure: StudioMotive.Measure) -> Double {
        switch measure {
        case .sleepHours: return 10.0 / 60.0
        case .stressScore: return 3
        case .ageLess: return 0.2
        default: return 0
        }
    }

    /// The reading, or nil without a value for this week.
    public static func make(_ measure: StudioMotive.Measure, now: Double?, start: Double?) -> StudioMotiveReading? {
        guard let now, now.isFinite else { return nil }
        return StudioMotiveReading(measure: measure, now: now, start: start.flatMap { $0.isFinite ? $0 : nil })
    }

    /// The mean of a week's daily values, or nil with fewer than `minimumDays` readings.
    public static func weekMean(_ values: [Double]) -> Double? {
        let v = values.filter(\.isFinite)
        return v.count >= minimumDays ? v.reduce(0, +) / Double(v.count) : nil
    }

    /// This week against the first one, nil when there is no first week or the change is within the noise.
    public var change: Double? {
        guard let start else { return nil }
        let d = now - start
        return abs(d) >= Self.notable(measure) ? d : nil
    }
}
