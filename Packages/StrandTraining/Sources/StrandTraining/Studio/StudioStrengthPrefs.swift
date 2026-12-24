import Foundation

// MARK: - Training Studio: how the wearer likes to lift (round-2 plan D)
//
// One optional block in the setup. Nil, or every field nil, leaves the engine exactly as before, so older plans and
// their rows stay byte-identical. The builder fills each field from `recommended` (the coach's suggestion) and the
// wearer may change any of them.
//
// Analysis migration required: no. Preferences are input; the reasons describe the input.

/// Which implements the plan reaches for first. Equipment the wearer lacks stays excluded whatever the style.
public enum StudioStrengthStyle: String, Codable, CaseIterable, Sendable { case mixed, freeWeights, machines, bodyweight }
/// Whether two exercises that do not compete run back to back.
public enum StudioSupersetUse: String, Codable, CaseIterable, Sendable { case never, whenShort, often }
/// What changes from one block to the next. Main lifts always stay, so their progress can be seen.
public enum StudioRotation: String, Codable, CaseIterable, Sendable { case keep, accessories, accessoriesAndVariants }
/// How long a strength session may be.
public enum StudioSessionLength: String, Codable, CaseIterable, Sendable {
    case short, standard, long

    /// NOOP: 40, 60 and 80 minutes. Weekly volume matters for the result, not a session's length (Schoenfeld 2019).
    public var minutes: Int {
        switch self {
        case .short: return 40
        case .standard: return 60
        case .long: return 80
        }
    }
}

/// A harder form of a main lift for a second weekly session of the same movement.
public enum StudioLiftVariant: String, Codable, CaseIterable, Sendable {
    /// Two seconds still at the bottom.
    case paused
    /// Four seconds down.
    case slowLowering
    /// From a low plate (hinge only).
    case deficit

    /// The tempo the variant writes on its working sets (down, pause, up, top), nil for the deficit.
    public var tempo: String? {
        switch self {
        case .paused: return "2-2-1-0"
        case .slowLowering: return "4-0-1-0"
        case .deficit: return nil
        }
    }
}

/// Why an exercise is in a session, for the chip under it and the "Why this exercise" sheet.
public enum StudioExerciseReason: Codable, Hashable, Sendable {
    case mainLift(TrainingMovementPattern)
    /// A lift a strength goal names (`ExerciseIdentity` key).
    case goalLift(String)
    case focus(TrainingBodyRegion)
    case spares(BodyCare.Part)
    case chosen
    case style(StudioStrengthStyle)
    case rotated
    case pairedForTime
    /// Part of a published programme run as published (`StudioProgrammes`).
    case programme(String)
    /// An extra with no reason of its own.
    case supportsMainLifts
    /// Added for the sport the wearer plays (`StudioSports`, round-2 plan E slice 5), by `StudioGoal.Sport` raw value.
    case sport(String)
}

/// The one reader of an exercise's reasons for the chip and the "Why this exercise" sheet (round-2 plan D.8): what the
/// solver wrote, else what the slot shows (an old plan), else "Supports the main lifts".
public enum StudioExerciseWhy {
    public static func reasons(_ exercise: StudioExercise) -> [StudioExerciseReason] {
        if let why = exercise.why, !why.isEmpty { return why }
        if let slot = exercise.slot, SolverStrength.mainPatterns.contains(slot.pattern) { return [.mainLift(slot.pattern)] }
        return [.supportsMainLifts]
    }
}

public struct StudioStrengthPrefs: Codable, Equatable, Hashable, Sendable {
    public var style: StudioStrengthStyle?
    public var supersets: StudioSupersetUse?
    public var rotation: StudioRotation?
    public var length: StudioSessionLength?
    /// Regions to give extra work without a muscle goal (a weak back).
    public var focus: [TrainingBodyRegion]?
    /// Swaps on the board kept through every rebuild, keyed like the old planner's.
    public var pins: [PlanPin]?
    /// How loads move from session to session; nil lets the engine choose (linear for a beginner, double progression
    /// otherwise), `.off` keeps every load in the wearer's hands (the old planner's "exclude from progression").
    public var progression: ProgressionPolicy?
    /// A published programme run as published (`StudioProgrammes`): its sessions take turns A, B, A then B, A, B.
    public var programme: String?

    public init(style: StudioStrengthStyle? = nil, supersets: StudioSupersetUse? = nil, rotation: StudioRotation? = nil,
                length: StudioSessionLength? = nil, focus: [TrainingBodyRegion]? = nil, pins: [PlanPin]? = nil,
                progression: ProgressionPolicy? = nil, programme: String? = nil) {
        self.style = style; self.supersets = supersets; self.rotation = rotation; self.length = length
        self.focus = focus; self.pins = pins; self.progression = progression; self.programme = programme
    }

    /// Whether every field is unset, which the engine reads as "as before".
    public var isEmpty: Bool {
        style == nil && supersets == nil && rotation == nil && length == nil && (focus ?? []).isEmpty
            && (pins ?? []).isEmpty && progression == nil && programme == nil
    }

    /// The coach's suggestion, which the builder shows first:
    /// - style: body weight at home or outside, mixed for a beginner in a gym, free weights for anyone else there;
    /// - supersets when time is short;
    /// - accessories change between blocks for the experienced, nothing for beginners (who learn the movements);
    /// - a short session when the usual training day has 45 minutes or fewer.
    public static func recommended(goals: StudioGoalStack, experience: TrainingExperience, place: PlanIntent.Place,
                                   availability: StudioAvailability) -> StudioStrengthPrefs {
        let style: StudioStrengthStyle
        switch place {
        case .home, .outside: style = .bodyweight
        case .gym: style = experience == .beginner ? .mixed : .freeWeights
        }
        let days = availability.days.map(\.minutes).filter { $0 > 0 }.sorted()
        let usual = days.isEmpty ? 60 : days[days.count / 2]
        let length: StudioSessionLength = usual <= 45 ? .short : (usual >= 90 && goals.goals.first?.isStrength == true
                                                                   ? .long : .standard)
        return StudioStrengthPrefs(style: style, supersets: .whenShort,
                                   rotation: experience == .beginner ? .keep : .accessories, length: length)
    }
}
