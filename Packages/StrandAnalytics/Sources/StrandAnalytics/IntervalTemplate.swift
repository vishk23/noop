import Foundation

/// An interval workout the wearer picks in the start sheet (owner 2026-12-12, "intervals in every workout"): a
/// warm-up, blocks of work and recovery repeated, and a cool-down. Starting a workout with one copies its phases into
/// the workout's `WorkoutGuidance`, which runs the session on both phones. Six are built in; the wearer's own are kept
/// in the core's store (`intervalTemplate`) and so travel with a backup.
///
/// Analysis migration required: no. Templates are the wearer's input and change nothing derived.
public struct IntervalTemplate: Codable, Equatable, Sendable, Identifiable {
    /// One block: a work phase and its recovery, done `repeats` times. Blocks do not nest.
    public struct Block: Codable, Equatable, Sendable {
        public var work: WorkoutGuidance.Phase
        public var recovery: WorkoutGuidance.Phase?
        public var repeats: Int

        public init(work: WorkoutGuidance.Phase, recovery: WorkoutGuidance.Phase? = nil, repeats: Int = 1) {
            self.work = work; self.recovery = recovery
            self.repeats = min(max(repeats, 1), Self.maxRepeats)
        }

        public static let maxRepeats = 30
    }

    /// The built-in templates, by a key both platforms word.
    public enum BuiltIn: String, Codable, CaseIterable, Sendable {
        case fourByFour, tenByOne, thirtyThirty, eightBy400, tabata, pyramid
    }

    public let id: String
    public var name: String
    /// The built-in template this is; nil for the wearer's own.
    public var builtIn: BuiltIn?
    public var warmup: WorkoutGuidance.Phase?
    public var blocks: [Block]
    public var cooldown: WorkoutGuidance.Phase?

    public init(id: String = UUID().uuidString, name: String, builtIn: BuiltIn? = nil,
                warmup: WorkoutGuidance.Phase? = nil, blocks: [Block], cooldown: WorkoutGuidance.Phase? = nil) {
        self.id = id; self.name = name; self.builtIn = builtIn
        self.warmup = warmup; self.blocks = blocks; self.cooldown = cooldown
    }

    /// The phases in the order they are done, every repeat its own copy. The recovery after the very last work
    /// phase is left out: the cool-down follows straight on.
    public var phases: [WorkoutGuidance.Phase] {
        var out: [WorkoutGuidance.Phase] = []
        if let warmup { out.append(WorkoutGuidance.copy(warmup)) }
        for (b, block) in blocks.enumerated() {
            for r in 0..<block.repeats {
                out.append(WorkoutGuidance.copy(block.work))
                let last = b == blocks.count - 1 && r == block.repeats - 1
                if let recovery = block.recovery, !last { out.append(WorkoutGuidance.copy(recovery)) }
            }
        }
        if let cooldown { out.append(WorkoutGuidance.copy(cooldown)) }
        return out
    }

    /// A template a workout can start with: a name, at least one block, at most 64 phases, each phase valid.
    public var isValid: Bool {
        let list = phases
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !blocks.isEmpty
            && !list.isEmpty && list.count <= 64 && list.allSatisfy(\.isValid)
    }

    /// Whether a phase ends by distance, so the workout needs GPS.
    public var requiresGPS: Bool { phases.contains { $0.meters != nil } }

    /// The planned time in seconds, nil when a phase ends by distance (its time depends on the pace).
    public var plannedSeconds: Double? {
        var total = 0.0
        for p in phases {
            guard let s = p.seconds, p.meters == nil else { return nil }
            total += s
        }
        return total
    }

    /// Work phases in all.
    public var workCount: Int { blocks.reduce(0) { $0 + $1.repeats } }

    // MARK: Built in

    /// The six built-in templates, each with a warm-up and a cool-down. Zones follow the usual reading of each
    /// workout: 4×4 at zone 4, short and Tabata efforts at zone 5, recoveries easy.
    public static let builtIns: [IntervalTemplate] = BuiltIn.allCases.map(builtIn)

    public static func builtIn(_ key: BuiltIn) -> IntervalTemplate {
        typealias P = WorkoutGuidance.Phase
        let warm = P(kind: .warmup, seconds: 600, targetZone: 2)
        let cool = P(kind: .cooldown, seconds: 300, targetZone: 1)
        func work(_ s: Double, zone: Int) -> P { P(kind: .work, seconds: s, targetZone: zone) }
        func easy(_ s: Double) -> P { P(kind: .recovery, seconds: s, targetZone: 1) }
        let blocks: [Block]
        var warmup = warm
        switch key {
        case .fourByFour: blocks = [Block(work: work(240, zone: 4), recovery: easy(180), repeats: 4)]
        case .tenByOne: blocks = [Block(work: work(60, zone: 5), recovery: easy(60), repeats: 10)]
        case .thirtyThirty: blocks = [Block(work: work(30, zone: 5), recovery: easy(30), repeats: 10)]
        case .eightBy400:
            blocks = [Block(work: P(kind: .work, meters: 400, targetZone: 4), recovery: easy(90), repeats: 8)]
        case .tabata:
            warmup = P(kind: .warmup, seconds: 480, targetZone: 2)
            blocks = [Block(work: work(20, zone: 5), recovery: P(kind: .recovery, seconds: 10), repeats: 8)]
        case .pyramid:
            blocks = [60.0, 120, 180, 120, 60].map { Block(work: work($0, zone: 4), recovery: easy($0), repeats: 1) }
        }
        return IntervalTemplate(id: "builtin.\(key.rawValue)", name: key.rawValue, builtIn: key,
                                warmup: warmup, blocks: blocks, cooldown: cool)
    }

    /// A fresh template to edit: ten minutes in, five times three minutes hard and two easy, five minutes out.
    public static func blank(name: String) -> IntervalTemplate {
        IntervalTemplate(name: name,
                         warmup: .init(kind: .warmup, seconds: 600, targetZone: 2),
                         blocks: [Block(work: .init(kind: .work, seconds: 180, targetZone: 4),
                                        recovery: .init(kind: .recovery, seconds: 120, targetZone: 1), repeats: 5)],
                         cooldown: .init(kind: .cooldown, seconds: 300, targetZone: 1))
    }

    /// A copy the wearer can change: a new identity, no built-in key.
    public func ownCopy(name: String) -> IntervalTemplate {
        IntervalTemplate(name: name, warmup: warmup, blocks: blocks, cooldown: cooldown)
    }

    // MARK: Which workouts

    /// Whether a sport can run with intervals: endurance sports and HIIT, not strength, yoga or mobility.
    public static func offered(forSport sport: String) -> Bool {
        let key = sport.lowercased().filter(\.isLetter)
        if ["yoga", "pilates", "stretch", "mobility", "meditat", "breath", "barre", "taichi"]
            .contains(where: key.contains) { return false }
        if ["hiit", "highintensity", "tabata", "bootcamp", "crossfit", "circuit"].contains(where: key.contains) {
            return true
        }
        return SessionRatingPolicy.family(forSport: sport) == .steadyEndurance
            || SessionRatingPolicy.family(forSport: sport) == .swimming
    }
}
