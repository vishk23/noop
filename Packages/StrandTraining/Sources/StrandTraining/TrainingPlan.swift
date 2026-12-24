import Foundation

public enum TrainingWeekday: Int, Codable, CaseIterable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
}

public enum TrainingWeekStart: String, Codable, CaseIterable, Sendable {
    case monday
    case sunday

    /// The setting the wearer's training week start is kept under, on both platforms.
    public static let settingKey = "training.weekStartsOn"

    /// The one resolver of the training week start (Training Load plan Q76): the stored setting, Monday unless the
    /// wearer chose Sunday. The week strip, the guidance, the diet plan and the planned week all read it, so they
    /// cannot start the same week on two different days. Never the device calendar's own first weekday.
    public static func resolve(stored raw: String?) -> TrainingWeekStart {
        TrainingWeekStart(rawValue: raw ?? "") ?? .monday
    }

    /// `resolve(stored:)` over the setting in `defaults`.
    public static func stored(_ defaults: UserDefaults = .standard) -> TrainingWeekStart {
        resolve(stored: defaults.string(forKey: settingKey))
    }

    /// From a `Calendar.firstWeekday` number (1 Sunday, anything else Monday), the form the guidance passes.
    public init(firstWeekday: Int) {
        self = firstWeekday == 1 ? .sunday : .monday
    }

    /// As a `Calendar.firstWeekday` number: 1 Sunday, 2 Monday.
    public var firstWeekday: Int { self == .sunday ? 1 : 2 }

    /// The seven weekdays in the order this week start shows them (N2): the planner board's columns, the week strip.
    public var weekdays: [TrainingWeekday] {
        self == .sunday ? [.sunday] + TrainingWeekday.allCases.filter { $0 != .sunday } : TrainingWeekday.allCases
    }
}

public struct TrainingDayOverride: Identifiable, Codable, Equatable, Sendable {
    public var id: String { day }
    public let day: String
    public var routineIds: [UUID]
    public var isRest: Bool

    public init(day: String, routineIds: [UUID] = [], isRest: Bool = false) {
        self.day = day
        self.routineIds = routineIds
        self.isRest = isRest
    }
}

public struct TrainingPlan: Codable, Equatable, Sendable {
    public var routines: [TrainingRoutine]
    public var schedule: [TrainingWeekday: [UUID]]
    public var overrides: [TrainingDayOverride]
    public var weekStartsOn: TrainingWeekStart
    /// Plans whose sessions take turns (`TrainingRotation`). Nil and empty mean every day keeps its weekday.
    public var rotations: [TrainingRotation]?

    public init(routines: [TrainingRoutine] = [], schedule: [TrainingWeekday: [UUID]] = [:],
                overrides: [TrainingDayOverride] = [], weekStartsOn: TrainingWeekStart = .monday,
                rotations: [TrainingRotation]? = nil) {
        self.routines = routines
        self.schedule = schedule
        self.overrides = overrides
        self.weekStartsOn = weekStartsOn
        self.rotations = rotations
    }

    /// The one answer to what a day holds: a day's own change wins, then a rotation's turn, then the weekday.
    public func effectiveRoutineIds(day: String, weekday: TrainingWeekday) -> [UUID] {
        if let override = overrides.last(where: { $0.day == day }) {
            return override.isRest ? [] : valid(override.routineIds)
        }
        var ids = schedule[weekday] ?? []
        for rotation in rotations ?? [] {
            guard let turn = rotation.routine(on: day) else { continue }
            let own = Set(rotation.routineIds)
            guard let at = ids.firstIndex(where: own.contains) else { continue }
            ids = ids.enumerated().compactMap { index, id in
                index == at ? turn : (own.contains(id) ? nil : id)
            }
        }
        return valid(ids)
    }

    public func routines(day: String, weekday: TrainingWeekday) -> [TrainingRoutine] {
        let byId = Dictionary(uniqueKeysWithValues: routines.map { ($0.id, $0) })
        return effectiveRoutineIds(day: day, weekday: weekday).compactMap { byId[$0] }
    }

    private func valid(_ ids: [UUID]) -> [UUID] {
        let known = Set(routines.map(\.id))
        var seen = Set<UUID>()
        return ids.filter { known.contains($0) && seen.insert($0).inserted }
    }
}
