import Foundation

// RunWeekPlanner.swift — the running plan's week for runners past the run-walk ladder (Training Load plan §9.3
// Paket 3, Q37 to Q39, Q75; release B).
//
// Two kinds:
//   - leisure ("Freizeit"): three to five days, at least 80 % of the minutes easy, one hard session on up to three
//     days, two on four or more (Q37);
//   - ambitious: up to seven days, phases towards a race (base, build, peak) and two weeks of tapering before it
//     (Q37). The taper follows Bosquet et al. (2007, Med Sci Sports Exerc 39:1358), whose meta-analysis found a
//     two-week taper cutting volume by about 41 to 60 % while keeping intensity works best: the second-to-last
//     week runs at 70 %, race week at 50 %.
// Guards (Q38, Q75): no session longer than 110 % of the longest run of the last 30 days (the rule the plan treats
// as the real protection, after Nielsen and colleagues' single-session spikes); the week grows by about 10 % and
// never by more than 20 % (a habit, said as a reason, never as an injury promise); every fourth week is lighter.
// Durations are minutes throughout, so the guard reads the same for everyone (Q75: time, not distance).
// The share of the long run (30 % of the week), the lighter week (80 %) and the hard sessions' length (20 % of the
// week) are NOOP's own choices, named here as such.

public enum RunWeekPlanner {

    public enum Kind: String, Codable, CaseIterable, Sendable { case leisure, ambitious }

    public enum Session: String, Codable, CaseIterable, Sendable {
        /// Easy running in the easy zone.
        case easy
        /// The week's long run, easy.
        case long
        /// Comfortably hard, continuous or in long blocks.
        case threshold
        /// Hard blocks of three to five minutes with easy jogging between.
        case intervals
    }

    public enum Phase: String, Codable, Sendable { case base, build, peak, taper, race }

    public struct Day: Codable, Equatable, Sendable {
        public let weekday: TrainingWeekday
        public let session: Session
        public let minutes: Int
    }

    public struct Week: Codable, Equatable, Sendable {
        public let days: [Day]
        public let phase: Phase?
        public let lighter: Bool
        /// The reason the week's size has, for the "why" line: grew, held by the 20 % ceiling, lighter, taper.
        public let reason: Reason
        public var minutes: Int { days.map(\.minutes).reduce(0, +) }
    }

    public enum Reason: String, Codable, Sendable {
        case grew, capped, lighter, taper, raceWeek, start
    }

    /// The guards' numbers (Q38).
    public static let sessionCeiling = 1.10
    public static let weeklyGrowth = 1.10
    public static let weeklyCeiling = 1.20
    public static let lighterEvery = 4
    /// NOOP's own choices (see the header).
    public static let lighterShare = 0.80
    public static let longShare = 0.30
    public static let hardShare = 0.20
    public static let easyFloor = 0.80
    /// Bosquet et al. 2007: the two weeks before a race.
    public static let taperShares = (secondToLast: 0.70, raceWeek: 0.50)

    /// The phase of a week `weeksToRace` before the race (0 is race week), nil without a race.
    public static func phase(weeksToRace: Int?) -> Phase? {
        guard let w = weeksToRace, w >= 0 else { return nil }
        switch w {
        case 0: return .race
        case 1: return .taper
        case 2...4: return .peak
        case 5...10: return .build
        default: return .base
        }
    }

    /// The week's running minutes: last week's grown by 10 % and never more than 20 % (Q38), lighter every fourth
    /// week, tapered before a race. `lastWeekMinutes` is what was run; a first week starts from `startMinutes`.
    public static func weekMinutes(lastWeekMinutes: Int?, startMinutes: Int, weekIndex: Int,
                                   weeksToRace: Int?) -> (minutes: Int, reason: Reason, lighter: Bool) {
        let base = Double(lastWeekMinutes ?? startMinutes)
        if let w = weeksToRace, w == 0 { return (Int((base * taperShares.raceWeek).rounded()), .raceWeek, false) }
        if let w = weeksToRace, w == 1 { return (Int((base * taperShares.secondToLast).rounded()), .taper, false) }
        if weekIndex > 0 && (weekIndex + 1) % lighterEvery == 0 {
            return (Int((base * lighterShare).rounded()), .lighter, true)
        }
        guard lastWeekMinutes != nil else { return (startMinutes, .start, false) }
        let grown = base * weeklyGrowth
        let ceiling = base * weeklyCeiling
        return (Int(min(grown, ceiling).rounded()), grown > ceiling ? .capped : .grew, false)
    }

    /// The week laid out on the wearer's days (Q37): the long run on the last day, the hard sessions spread so no
    /// two follow each other, the rest easy; every session within 110 % of the longest recent run (Q38).
    public static func week(kind: Kind, days chosen: [TrainingWeekday], lastWeekMinutes: Int?, startMinutes: Int,
                            longestRecentMinutes: Int?, weekIndex: Int, weeksToRace: Int?) -> Week {
        let allowed = kind == .leisure ? 3...5 : 1...7
        let days = Array(chosen.sorted { $0.rawValue < $1.rawValue }.prefix(allowed.upperBound))
        let phase = kind == .ambitious ? phase(weeksToRace: weeksToRace) : nil
        let size = weekMinutes(lastWeekMinutes: lastWeekMinutes, startMinutes: startMinutes, weekIndex: weekIndex,
                               weeksToRace: kind == .ambitious ? weeksToRace : nil)
        guard !days.isEmpty else { return Week(days: [], phase: phase, lighter: size.lighter, reason: size.reason) }
        let total = Double(size.minutes)
        let ceiling = longestRecentMinutes.map { Double($0) * sessionCeiling } ?? .infinity

        var hardCount = days.count <= 3 ? 1 : 2
        if days.count == 1 || size.lighter || phase == .race || phase == .base && kind == .ambitious && days.count <= 3 {
            hardCount = days.count == 1 ? 0 : min(hardCount, 1)
        }
        if size.lighter { hardCount = 0 }
        // Hard sessions sit on days apart from each other and from the long run (the last day).
        var kinds = Array(repeating: Session.easy, count: days.count)
        if days.count >= 2 { kinds[days.count - 1] = .long }
        var placed = 0
        var i = 0
        while placed < hardCount && i < days.count - 1 {
            let prevHard = i > 0 && kinds[i - 1] != .easy
            let nextLong = i + 1 == days.count - 1 && days.count >= 3 && hardCount < 2
            if !prevHard && !nextLong {
                kinds[i] = placed % 2 == 0 ? .threshold : .intervals
                placed += 1
                i += 2
            } else {
                i += 1
            }
        }
        // Minutes: the long run its share, each hard session its share, the easy days share the rest equally.
        let longMinutes = days.count >= 2 ? min(total * longShare, ceiling) : min(total, ceiling)
        let hardMinutes = min(total * hardShare / Double(max(placed, 1)), ceiling)
        let easyDays = kinds.filter { $0 == .easy }.count
        let rest = total - (days.count >= 2 ? longMinutes : 0) - hardMinutes * Double(placed)
        let easyMinutes = easyDays > 0 ? min(max(rest, 0) / Double(easyDays), ceiling) : 0
        var out = zip(days, kinds).map { day, kind -> Day in
            let m: Double
            switch kind {
            case .long: m = longMinutes
            case .threshold, .intervals: m = hardMinutes
            case .easy: m = days.count == 1 ? longMinutes : easyMinutes
            }
            return Day(weekday: day, session: kind, minutes: max(10, Int(m.rounded())))
        }
        // The caps on the easy days can leave the hard sessions above a fifth of what is left: shorten them so
        // at least 80 % stays easy (Q37).
        let easyTotal = out.filter { $0.session == .easy || $0.session == .long }.map(\.minutes).reduce(0, +)
        let hardAllowed = Int((Double(easyTotal) * (1 - easyFloor) / easyFloor).rounded(.down))
        if placed > 0 {
            let each = max(10, min(Int(hardMinutes.rounded()), hardAllowed / placed))
            out = out.map { d in
                d.session == .threshold || d.session == .intervals ? Day(weekday: d.weekday, session: d.session, minutes: each) : d
            }
        }
        return Week(days: out, phase: phase, lighter: size.lighter, reason: size.reason)
    }

    /// The share of the week's minutes that is easy (long runs count as easy), for the 80 % rule (Q37).
    public static func easyShare(_ week: Week) -> Double {
        let total = Double(week.minutes)
        guard total > 0 else { return 1 }
        let easy = week.days.filter { $0.session == .easy || $0.session == .long }.map(\.minutes).reduce(0, +)
        return Double(easy) / total
    }
}
