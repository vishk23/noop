import Foundation

// Proven systems (ui-brief.md §6, entry "Proven systems"): named starting points built on methods with a long record,
// each a goal stack, a periodization model and a usual week. A system is not a fixed programme: the solver fits it to
// the wearer's week, profile and limits like any other request, and the builder opens on the week card so the days
// can be changed first. Texts (name, method, who it suits) live in the app layer; the core holds only what shapes the
// plan, so both platforms build the same plan from the same system.
//
// Analysis migration required: no.

public struct StudioSystem: Identifiable, Equatable, Sendable {
    public enum Area: String, CaseIterable, Sendable { case running, cycling, strength, hybrid, health }

    public let id: String
    public let area: Area
    /// The goals in rank order. A race's day is set from `eventWeeks` when the system is taken up.
    public let goals: [StudioGoal]
    /// Weeks from the plan's first day to the race, for systems built around one.
    public let eventWeeks: Int?
    public let periodization: StudioPeriodization
    public let days: [StudioAvailability.Day]
    /// Plan length when no race sets it.
    public let openEndedWeeks: Int
    /// The experience the system assumes at least; the builder says so where the wearer's is lower.
    public let experience: TrainingExperience
    /// The running a system presumes (its "who it suits" line), offered as the stated start when nothing is recorded:
    /// without it a wearer with no runs on record starts from zero, and a 10 km plan collapses into holding on.
    /// Recorded runs always win (`StudioSetup.effectiveProfile`).
    public var presumedLongestRunMinutes: Int? = nil
    public var presumedWeeklyRunMinutes: Int? = nil

    // A system's weeks are never shorter than the engine's own minimal build from the start it presumes
    // (`Periodization.minimalBuildWeeks` plus the taper), so a system never warns its own wearer that the date is close.

    public var weeklyMinutes: Int { days.reduce(0) { $0 + $1.minutes } }
    public var sessionsPerWeek: Int { days.filter { $0.minutes > 0 }.count }
    public var weeks: Int { eventWeeks ?? openEndedWeeks }

    /// The goal stack for a plan starting on `startDay`: every race gets its day `eventWeeks` later (the last day of
    /// that week), as the main event of the plan.
    public func goalStack(startDay: String) -> StudioGoalStack {
        StudioGoalStack(goals.map { goal in
            guard goal.kind == .race, let weeks = eventWeeks else { return goal }
            var dated = goal
            dated.dueDay = StudioDay.add(startDay, weeks * 7 - 1)
            dated.tier = .a
            return dated
        })
    }

    public var availability: StudioAvailability { StudioAvailability(days: days) }
}

public enum StudioSystems {
    private static func week(_ entries: [(TrainingWeekday, Int)]) -> [StudioAvailability.Day] {
        entries.map { StudioAvailability.Day(weekday: $0.0, minutes: $0.1) }
    }

    private static func race(_ meters: Double, _ family: PlannedDay.Family = .running) -> StudioGoal {
        StudioGoal(id: "race", kind: .race, family: family, distanceM: meters)
    }

    /// Every system, in the order the list shows them: running from short to long, then cycling, strength, hybrid
    /// and health.
    public static let all: [StudioSystem] = [
        StudioSystem(id: "first-5k", area: .running, goals: [race(5_000)], eventWeeks: 17, periodization: .linear,
                     days: week([(.tuesday, 30), (.thursday, 30), (.saturday, 40)]), openEndedWeeks: 17,
                     experience: .beginner),
        StudioSystem(id: "10k-12-weeks", area: .running, goals: [race(10_000)], eventWeeks: 12,
                     periodization: .pyramidal,
                     days: week([(.monday, 40), (.wednesday, 45), (.friday, 40), (.sunday, 70)]), openEndedWeeks: 12,
                     experience: .beginner, presumedLongestRunMinutes: 45, presumedWeeklyRunMinutes: 90),
        StudioSystem(id: "half-marathon", area: .running, goals: [race(21_097.5)], eventWeeks: 14,
                     periodization: .pyramidal,
                     days: week([(.tuesday, 50), (.wednesday, 40), (.friday, 45), (.sunday, 100)]), openEndedWeeks: 14,
                     experience: .intermediate, presumedLongestRunMinutes: 60, presumedWeeklyRunMinutes: 120),
        StudioSystem(id: "marathon", area: .running, goals: [race(42_195)], eventWeeks: 18, periodization: .block,
                     days: week([(.tuesday, 60), (.wednesday, 45), (.thursday, 60), (.saturday, 45), (.sunday, 150)]),
                     openEndedWeeks: 18, experience: .intermediate, presumedLongestRunMinutes: 120,
                     presumedWeeklyRunMinutes: 240),
        StudioSystem(id: "polarized-base", area: .running,
                     goals: [StudioGoal(id: "endurance", kind: .endurance, family: .running)], eventWeeks: nil,
                     periodization: .polarized,
                     days: week([(.monday, 45), (.tuesday, 50), (.thursday, 45), (.saturday, 60), (.sunday, 80)]),
                     openEndedWeeks: 12, experience: .intermediate, presumedLongestRunMinutes: 45,
                     presumedWeeklyRunMinutes: 120),
        StudioSystem(id: "ride-stronger", area: .cycling,
                     goals: [StudioGoal(id: "endurance", kind: .endurance, family: .cycling)], eventWeeks: nil,
                     periodization: .polarized,
                     days: week([(.tuesday, 60), (.thursday, 60), (.saturday, 120), (.sunday, 90)]),
                     openEndedWeeks: 12, experience: .beginner),
        StudioSystem(id: "linear-full-body", area: .strength, goals: [StudioGoal(id: "strength", kind: .strength)],
                     eventWeeks: nil, periodization: .linear,
                     days: week([(.monday, 60), (.wednesday, 60), (.friday, 60)]), openEndedWeeks: 12,
                     experience: .beginner),
        StudioSystem(id: "upper-lower-muscle", area: .strength, goals: [StudioGoal(id: "muscle", kind: .muscle)],
                     eventWeeks: nil, periodization: .undulating,
                     days: week([(.monday, 60), (.tuesday, 60), (.thursday, 60), (.friday, 60)]), openEndedWeeks: 12,
                     experience: .intermediate),
        StudioSystem(id: "strength-blocks", area: .strength,
                     goals: [StudioGoal(id: "strength", kind: .strength), StudioGoal(id: "muscle", kind: .muscle)],
                     eventWeeks: nil, periodization: .block,
                     days: week([(.monday, 75), (.wednesday, 75), (.friday, 75), (.saturday, 60)]), openEndedWeeks: 12,
                     experience: .advanced),
        StudioSystem(id: "hybrid", area: .hybrid,
                     goals: [StudioGoal(id: "strength", kind: .strength),
                             StudioGoal(id: "endurance", kind: .endurance, family: .running)],
                     eventWeeks: nil, periodization: .automatic,
                     days: week([(.monday, 60), (.tuesday, 45), (.thursday, 60), (.saturday, 60), (.sunday, 60)]),
                     openEndedWeeks: 12, experience: .intermediate),
        StudioSystem(id: "lean-and-healthy", area: .health,
                     goals: [StudioGoal(id: "weight", kind: .weightLoss), StudioGoal(id: "health", kind: .health)],
                     eventWeeks: nil, periodization: .automatic,
                     days: week([(.monday, 45), (.wednesday, 45), (.friday, 45), (.saturday, 60)]), openEndedWeeks: 12,
                     experience: .beginner),
        StudioSystem(id: "short-daily", area: .health,
                     goals: [StudioGoal(id: "health", kind: .health), StudioGoal(id: "mobility", kind: .mobility)],
                     eventWeeks: nil, periodization: .automatic,
                     days: week([(.monday, 20), (.tuesday, 20), (.wednesday, 20), (.thursday, 20), (.friday, 20),
                                 (.saturday, 30)]),
                     openEndedWeeks: 8, experience: .beginner),
    ]

    public static func system(id: String) -> StudioSystem? { all.first { $0.id == id } }
}
