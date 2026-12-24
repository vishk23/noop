import Foundation

/// When the app offers an own plan a lighter week (Q75 of the 2026-12-08 decisions).
///
/// A published system keeps its own lighter weeks and the per-exercise rule (three missed sessions, ten per cent
/// off) keeps working underneath; this is for the plan the wearer built, which has neither a schedule of lighter
/// weeks nor a reason to take one blindly. The signal is the wearer's own: the estimated one-rep max of a main lift
/// falls, three sessions in a row, below what the six weeks before showed as its usual spread. It is only ever an
/// offer, never applied by itself, and never during a diet, where falling numbers are expected and a lighter week
/// would not mend them.
///
/// The spread is the standard deviation of the baseline sessions, with a floor of 2 % of their mean so that a lift
/// repeated at one weight (no spread at all) does not read every small dip as a fall.
///
/// Analysis migration required: no. An offer read from logged sets, nothing stored is derived from it.
public enum LighterWeekOffer {

    /// One logged session of a lift: its day and the best estimated one-rep max of its working sets.
    public struct Session: Equatable, Sendable {
        public let day: String
        public let e1rmKg: Double
        public init(day: String, e1rmKg: Double) { self.day = day; self.e1rmKg = e1rmKg }
    }

    public struct Offer: Equatable, Sendable {
        /// The main lifts whose numbers fell, in the plan's order.
        public let lifts: [String]
        /// The newest session the offer reads, so an answer holds until a newer one is logged.
        public let throughDay: String
    }

    public static let recentSessions = 3
    public static let baselineDays = 42
    public static let minimumBaseline = 4
    public static let spreadFloor = 0.02
    /// The newest falling session must be this recent, or the offer is about a past stretch.
    public static let freshDays = 10

    /// The offer for a plan's main lifts, or nil. `answeredThrough` is the `throughDay` of the last offer the wearer
    /// answered either way; nothing is offered again until a session after it.
    public static func evaluate(lifts: [(id: String, sessions: [Session])], today: String, dieting: Bool,
                                answeredThrough: String? = nil) -> Offer? {
        guard !dieting else { return nil }
        var falling: [String] = []
        var evaluable = 0
        var newest: String?
        for lift in lifts {
            guard let fell = falls(lift.sessions, today: today) else { continue }
            evaluable += 1
            if fell.falls {
                falling.append(lift.id)
                newest = max(newest ?? fell.through, fell.through)
            }
        }
        guard let through = newest, !falling.isEmpty, falling.count * 2 >= evaluable else { return nil }
        if let answeredThrough, through <= answeredThrough { return nil }
        return Offer(lifts: falling, throughDay: through)
    }

    /// Whether one lift fell, or nil when its log is too thin to say.
    static func falls(_ sessions: [Session], today: String) -> (falls: Bool, through: String)? {
        let ordered = sessions.filter { $0.e1rmKg > 0 && $0.day <= today }.sorted { $0.day < $1.day }
        guard ordered.count >= recentSessions + minimumBaseline else { return nil }
        let recent = Array(ordered.suffix(recentSessions))
        guard let last = recent.last, let age = TrainingBlockState.dayDifference(from: last.day, to: today),
              age <= freshDays, let first = recent.first else { return nil }
        let baseline = ordered.dropLast(recentSessions).filter { session in
            guard let gap = TrainingBlockState.dayDifference(from: session.day, to: first.day) else { return false }
            return gap > 0 && gap <= baselineDays
        }.map(\.e1rmKg)
        guard baseline.count >= minimumBaseline else { return nil }
        let mean = baseline.reduce(0, +) / Double(baseline.count)
        let variance = baseline.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(baseline.count - 1)
        let spread = max(variance.squareRoot(), mean * spreadFloor)
        return (recent.allSatisfy { $0.e1rmKg < mean - spread }, last.day)
    }

    /// Whether a plan is one the offer is for: the wearer's own or the builder's, without a published system's
    /// lighter weeks and not inside a lighter week already.
    public static func applies(to program: TrainingProgram, today: String) -> Bool {
        guard program.isActive, program.kind == .strength else { return false }
        switch program.origin.kind {
        case .own, .builder: break
        case .published, .imported: return false
        }
        if program.origin.board?.templateId != nil { return false }
        if let block = program.block, block.deloadInFinalWeek || block.deloadEveryWeeks != nil,
           TrainingBlockState.resolve(block: block, today: today).map({ !$0.isFinished }) == true { return false }
        return TrainingBlockState.resolve(program: program, today: today)?.isDeload != true
    }

    /// The main lifts of a plan: the first exercise of each session, once each, in week order.
    public static func mainLifts(of program: TrainingProgram, routines: [TrainingRoutine]) -> [String] {
        var seen = Set<String>()
        return TrainingProgramEditing.inWeekOrder(routines.filter { $0.programId == program.id },
                                                  schedule: program.schedule)
            .compactMap { $0.exercises.first?.exerciseId }
            .filter { seen.insert($0).inserted }
    }
}
