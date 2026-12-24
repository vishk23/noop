import Foundation

// CyclePhaseResolver.swift — one cycle phase for every reader (training plan phase 3, §9.3 Paket 0 and Paket 6, Q54,
// Q55, Q59, Q60): the cycle page, Momentum, both dashboards, the widgets and the coach.
//
// The order is the wearer's own fact first: a logged period, then this cycle's measured temperature rise, then the
// engine's reading of the nights (`CyclePhaseEngine`). One audience rule decides who sees any of it, and a profile
// state (hormonal contraception, menopause, an irregular cycle) switches every phase reading off. Nothing here
// assumes a 28-day cycle: without a logged start or a measured rise there is no cycle day.

/// What the wearer said about their cycle. Stored as a string under `key`; "" (or nothing) is none.
public enum CycleContext: String, Equatable, Sendable, Codable, CaseIterable {
    case none = ""
    case hormonalContraception = "hormonal"
    case menopause
    case irregular

    public static let key = "cycle.context"

    public static func stored(_ raw: String?) -> CycleContext {
        raw.flatMap(CycleContext.init(rawValue:)) ?? .none
    }

    /// Whether phase logic may run at all: never with hormonal contraception, in menopause or with an irregular
    /// cycle, where a phase read from temperature would be a guess.
    public var allowsPhase: Bool { self == .none }
}

/// Who any cycle reading is for: one rule on both phones (Q59).
public enum CycleAudience {
    /// Female, or nonbinary with the female body formulas; cycle tracking on; no context that switches phases off.
    public static func applies(sex: String, bodyFormulaSex: String, trackingOn: Bool,
                               context: CycleContext = .none) -> Bool {
        guard trackingOn, context.allowsPhase else { return false }
        switch sex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "female": return true
        case "nonbinary": return bodyFormulaSex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "female"
        default: return false
        }
    }

    /// Whether the training plan asks about pregnancy and the time after a birth: the same people the cycle is for,
    /// whatever their cycle tracking. A profile whose sex was never set reads male, as the profile screens show it
    /// (iOS `Profile`, Android `ProfileStore`), so `nil` asks nothing; it used to read as "not given" and asked a
    /// man whether he was pregnant.
    public static func asksPregnancy(sex: String?, bodyFormulaSex: String) -> Bool {
        applies(sex: sex ?? "male", bodyFormulaSex: bodyFormulaSex, trackingOn: true)
    }
}

public enum CyclePhaseResolver {

    public enum Phase: String, Equatable, Sendable, Codable, CaseIterable {
        case period, follicular, shift, luteal
    }

    /// What decided the phase.
    public enum Source: String, Equatable, Sendable, Codable {
        /// A logged period start and its flow days.
        case loggedPeriod
        /// This cycle's temperature rise, counted from a logged start.
        case measuredShift
        /// A logged start past its period with no rise in this cycle yet (`CycleShiftRule`): the days before a rise.
        case noRiseYet
        /// The engine's reading of the nights alone.
        case engine
    }

    public struct Resolved: Equatable, Sendable {
        public let phase: Phase
        public let source: Source
        /// The cycle day counted from a logged start; nil when only the engine spoke.
        public let cycleDay: Int?

        public init(phase: Phase, source: Source, cycleDay: Int?) {
            self.phase = phase
            self.source = source
            self.cycleDay = cycleDay
        }
    }

    /// The phase of today: the logged period first, then this cycle's rise, then the engine. Nil when none of them
    /// says anything (the engine still learning or unsure, no log). With a logged start past its period and no rise
    /// yet, today is before the rise (follicular), never the engine's reading of one warm night: the cycle page draws
    /// those days follicular and says "no rise in temperature yet", and no reader may name a rise it does not show.
    ///
    /// - Parameters:
    ///   - cycleDay: today's day of the cycle counted from the newest logged start, when it is recent enough to be
    ///     this cycle.
    ///   - periodLength: the days of this cycle's period (its flow days, else five).
    ///   - shiftDay: this cycle's rise as a cycle day (`CycleShiftRule`), when there is one.
    ///   - engine: the engine's reading of the nights.
    public static func resolve(cycleDay: Int?, periodLength: Int, shiftDay: Int?,
                               engine: CyclePhaseEngine.Result?) -> Resolved? {
        if let cycleDay, cycleDay <= periodLength {
            return Resolved(phase: .period, source: .loggedPeriod, cycleDay: cycleDay)
        }
        if let cycleDay, let shiftDay {
            let phase: Phase = cycleDay < shiftDay - 1 ? .follicular : (cycleDay <= shiftDay + 1 ? .shift : .luteal)
            return Resolved(phase: phase, source: .measuredShift, cycleDay: cycleDay)
        }
        if let cycleDay {
            return Resolved(phase: .follicular, source: .noRiseYet, cycleDay: cycleDay)
        }
        guard let engine else { return nil }
        let phase: Phase
        switch engine.phase {
        case .follicular: phase = .follicular
        case .periOvulatory: phase = .shift
        case .luteal: phase = .luteal
        case .unknown, .learning: return nil
        }
        return Resolved(phase: phase, source: .engine, cycleDay: cycleDay)
    }
}
