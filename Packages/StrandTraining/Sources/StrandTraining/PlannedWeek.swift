import Foundation

// MARK: - One plan (Training Load plan §9.7, Q76)
//
// Before this there were two planners that did not know each other: the coach's day proposals
// (`PlanProposal`, kept in `coach-plans.json`) and the NOOP plans (`TrainingProgram`, routines on weekdays).
// Today read "a committed coach session, else a routine", the diet plan guessed training days from words in the
// coach's free text, and nothing could ask what the week holds. `PlannedDay` is one dated entry of any planner,
// stored in the `plannedDay` table, and `PlannedWeek` is the one reader that unions the active plan's weekdays,
// its per-day overrides and the dated entries into the days of a week.

/// One planned day entry, whichever planner wrote it.
public struct PlannedDay: Codable, Equatable, Sendable, Identifiable {
    /// The planner an entry comes from.
    public enum Source: String, Codable, CaseIterable, Sendable {
        /// A routine of the active NOOP plan, placed on a day by its weekday or a per-day override. Not stored:
        /// `PlannedWeek` derives these from the plan, so a routine moved in the builder moves here too.
        case routine
        /// A coach day proposal (`PlanProposal`).
        case coach
        case runPlan
        case walkPlan
        /// A dated session of the Training Studio plan (`StudioPlan`), the session itself in `detail`.
        case studio
    }

    /// How hard the day is meant to be. The coach's coarse vocabulary, which every planner can name.
    public enum Intent: String, Codable, CaseIterable, Sendable {
        case rest, easy, moderate, hard, mobility
    }

    /// What kind of activity an entry is, in a word the app chooses, so the wearer's language never changes what
    /// an entry means. The same list as the coach's `PlanProposal.SportFamily`.
    public enum Family: String, Codable, CaseIterable, Sendable {
        case running, cycling, walking, hiking, strength, mobility, swimming, rowing, hiit, other

        /// Whether the family is muscle-strengthening work.
        public var isStrength: Bool { self == .strength }
    }

    /// Where an entry stands.
    public enum Status: String, Codable, CaseIterable, Sendable {
        /// Suggested (by the coach) and not agreed to yet: not part of the plan.
        case proposed
        /// On the plan for its day.
        case planned
        /// It happened. `completionEvidence` says how it was matched, when it was.
        case done
        /// It did not happen; `skipReason` may say why.
        case skipped
        /// Moved to its current day from `movedFrom`; still on the plan.
        case moved
        /// The wearer said no to a suggestion. Kept, because a decline is information.
        case declined

        /// Whether the entry is on the plan for its day (to do or done).
        public var isOnPlan: Bool { self == .planned || self == .moved || self == .done }
        /// Whether the entry is still to do.
        public var isOpen: Bool { self == .planned || self == .moved }
    }

    /// Stable identity. A coach entry keeps its proposal id (upper-case UUID string), so an import of the same
    /// proposal twice lands on the same row.
    public let id: String
    /// "yyyy-MM-dd", the local day the entry is for.
    public var day: String
    public var source: Source
    public var intent: Intent
    public var family: Family?
    /// What the wearer reads: the coach's sport wording, a routine's title.
    public var title: String
    public var routineId: UUID?
    public var durationMin: Int?
    /// Heart-rate zone 1 to 5 the session is held in, when it has one.
    public var zone: Int?
    public var status: Status
    /// The day an entry was first planned for, once it moved.
    public var movedFrom: String?
    /// How a done entry was matched to a recorded session (JSON the planner that wrote it owns).
    public var completionEvidence: String?
    /// Why a skipped entry did not happen, when the wearer said (a planner's own reason id).
    public var skipReason: String?
    /// The planner's own full record (JSON), kept beside the shared columns so nothing it knows is lost.
    public var detail: String?
    public var createdAt: Int
    public var updatedAt: Int

    public init(id: String, day: String, source: Source, intent: Intent, family: Family? = nil, title: String,
                routineId: UUID? = nil, durationMin: Int? = nil, zone: Int? = nil, status: Status = .planned,
                movedFrom: String? = nil, completionEvidence: String? = nil, skipReason: String? = nil,
                detail: String? = nil, createdAt: Int, updatedAt: Int) {
        self.id = id; self.day = day; self.source = source; self.intent = intent; self.family = family
        self.title = title; self.routineId = routineId; self.durationMin = durationMin; self.zone = zone
        self.status = status; self.movedFrom = movedFrom; self.completionEvidence = completionEvidence
        self.skipReason = skipReason; self.detail = detail; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    /// Whether the entry is training that uses the most carbohydrate: strength work or a hard session. The diet
    /// plan's training days (`DietTrainingPlan`) are the days holding one, read by family and intent, never by
    /// words in the title.
    public var isTrainingDayForDiet: Bool {
        guard status.isOnPlan else { return false }
        if intent == .hard { return true }
        guard intent != .rest, intent != .mobility else { return false }
        return family?.isStrength ?? false
    }

    /// Whether the entry makes its day a diet training day as seen from `today` (decisions 2026-11-30 and S29, kept in
    /// the core so every platform reads the same days). A past Studio day counts only when it happened, since the
    /// recorded workouts already say what was done. A routine counts only from `today`, or from its plan's activation
    /// day `activatedOn` when that is later: a plan is a promise about the days ahead and is never projected into the
    /// past. Everything else counts as `isTrainingDayForDiet` says.
    public func countsForDiet(today: String, activatedOn: String? = nil) -> Bool {
        guard isTrainingDayForDiet else { return false }
        if source == .studio, day < today { return status == .done }
        guard source == .routine else { return true }
        return day >= max(today, activatedOn ?? today)
    }
}

/// The days of one week as every planner sees them: the active plan's routines by weekday and per-day override,
/// plus the dated entries of the coach, the run plan and the walk plan.
public struct PlannedWeek: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let day: String
        public let weekday: TrainingWeekday
        /// Everything on the day, in the order `PlannedWeek.precedence` reads it, rest entries included.
        public let items: [PlannedDay]
        /// True when a per-day override marked the day as rest.
        public let isRestOverride: Bool

        /// The one entry a surface names as "today's session": the first still-open entry in precedence order
        /// (coach, then routine, then run plan, then walk plan). A rest entry is never the session.
        public var primary: PlannedDay? {
            items.first { $0.status.isOpen && $0.intent != .rest }
        }

        /// Whether anything on the day is training the diet plan counts (strength or hard).
        public var isTrainingDayForDiet: Bool { items.contains(where: \.isTrainingDayForDiet) }

        /// Whether the diet plan counts the day as seen from `today` (`PlannedDay.countsForDiet`); `activatedOn` gives
        /// a routine entry's plan activation day.
        public func countsForDiet(today: String, activatedOn: (PlannedDay) -> String? = { _ in nil }) -> Bool {
            items.contains { $0.countsForDiet(today: today, activatedOn: activatedOn($0)) }
        }
    }

    /// The first day of the week, "yyyy-MM-dd".
    public let start: String
    public let weekStart: TrainingWeekStart
    /// Seven days from `start`.
    public let days: [Day]

    /// The order entries of one day are read in: a committed coach session first (it was agreed for that day), then a
    /// Studio session (the plan that replaces the others while active),
    /// then the plan's routine, then the run and the walk plan. This is the rule Today followed informally
    /// ("a committed coach session, else a routine planned for today"), now in one place.
    public static let precedence: [PlannedDay.Source] = [.coach, .studio, .routine, .runPlan, .walkPlan]

    /// The week containing `day`.
    ///
    /// - Parameters:
    ///   - plan: the active plans' routines, weekday schedule and per-day overrides (`WhoopStore.trainingPlan`).
    ///   - programKinds: each plan's kind by id, which names the family of its routines; a routine without one is
    ///     strength work, the kind every NOOP plan had before kinds existed.
    ///   - entries: the stored dated entries (`WhoopStore.plannedDays`). Proposed and declined entries are left
    ///     out: a suggestion nobody agreed to is not part of the plan.
    ///   - workouts: saved workouts of the week, which mark a routine done once a workout planned for that day was
    ///     run from it (`PlannedToday`).
    ///   - today: the local day now. A routine on a day before it that no workout was run from is not done and no
    ///     longer to do: it reads as `.skipped` (missed), never as still open, so a past week shows what did not
    ///     happen instead of a list of sessions to do.
    public static func resolve(containing day: String, weekStart: TrainingWeekStart, plan: TrainingPlan,
                               programKinds: [UUID: TrainingProgramKind] = [:], entries: [PlannedDay],
                               workouts: [NativeWorkout] = [], today: String) -> PlannedWeek {
        let start = Self.weekStart(containing: day, weekStart: weekStart)
        let keys = (0..<7).map { Self.addDays(start, $0) }
        let byId = Dictionary(plan.routines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let days = keys.map { key -> Day in
            let weekday = Self.weekday(of: key)
            let restOverride = plan.overrides.last(where: { $0.day == key })?.isRest ?? false
            let routineIds = plan.effectiveRoutineIds(day: key, weekday: weekday)
            let open = Set(PlannedToday.openRoutineIds(routineIds, day: key, workouts: workouts))
            let marks = Dictionary(entries.filter { $0.day == key && $0.source == .routine && $0.status == .skipped }
                .map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let routines: [PlannedDay] = routineIds.compactMap { id in
                guard let routine = byId[id] else { return nil }
                let kind = routine.programId.flatMap { programKinds[$0] } ?? .strength
                let itemId = routineItemId(day: key, routineId: id)
                let mark = open.contains(id) ? marks[itemId] : nil
                return PlannedDay(id: itemId, day: key, source: .routine,
                                  intent: kind == .mobility ? .mobility : .moderate,
                                  family: Self.family(of: kind), title: routine.title, routineId: id,
                                  status: open.contains(id) ? (key < today || mark != nil ? .skipped : .planned) : .done,
                                  skipReason: mark?.skipReason,
                                  createdAt: routine.createdAt, updatedAt: mark?.updatedAt ?? routine.updatedAt)
            }
            let dated = entries.filter { $0.day == key && $0.source != .routine && $0.status != .proposed
                && $0.status != .declined }
            let items = (routines + dated).enumerated().sorted { lhs, rhs in
                let l = precedence.firstIndex(of: lhs.element.source) ?? precedence.count
                let r = precedence.firstIndex(of: rhs.element.source) ?? precedence.count
                if l != r { return l < r }
                if lhs.element.source != .routine, lhs.element.createdAt != rhs.element.createdAt {
                    return lhs.element.createdAt < rhs.element.createdAt
                }
                return lhs.offset < rhs.offset
            }.map(\.element)
            return Day(day: key, weekday: weekday, items: items, isRestOverride: restOverride)
        }
        return PlannedWeek(start: start, weekStart: weekStart, days: days)
    }

    /// The id a routine's entry on a day has, the one a stored skip mark carries.
    public static func routineItemId(day: String, routineId: UUID) -> String {
        "routine:\(day):\(routineId.uuidString)"
    }

    /// The stored mark that says a plan's session on a day will not happen or did not, with the wearer's reason
    /// (L6: every plan, not only the coach's). Routine days are derived and never stored; only this mark is, under
    /// the derived entry's id, and `resolve` lays it over the day. Deleting it by that id undoes it. A session done
    /// after all reads as done whatever the mark says.
    public static func skipMark(_ item: PlannedDay, reason: PlanSkipReason?, now: Int) -> PlannedDay {
        PlannedDay(id: item.id, day: item.day, source: .routine, intent: item.intent, family: item.family,
                   title: item.title, routineId: item.routineId, status: .skipped, skipReason: reason?.rawValue,
                   createdAt: now, updatedAt: now)
    }

    /// The family a plan kind's routines belong to.
    public static func family(of kind: TrainingProgramKind) -> PlannedDay.Family {
        switch kind {
        case .strength: return .strength
        case .conditioning: return .hiit
        case .mobility: return .mobility
        }
    }

    // MARK: - Day arithmetic on "yyyy-MM-dd" keys (calendar days, no time zone involved)

    /// The first day of the week containing `day`.
    public static func weekStart(containing day: String, weekStart: TrainingWeekStart) -> String {
        let iso = weekday(of: day).rawValue
        let back = weekStart == .monday ? iso - 1 : iso % 7
        return addDays(day, -back)
    }

    /// The ISO weekday of a day key. An unreadable key reads as Monday.
    public static func weekday(of day: String) -> TrainingWeekday {
        guard let n = dayNumber(day) else { return .monday }
        // Day 0 (1970-01-01) was a Thursday, ISO weekday 4.
        return TrainingWeekday(rawValue: ((n % 7) + 7 + 3) % 7 + 1) ?? .monday
    }

    public static func addDays(_ day: String, _ offset: Int) -> String {
        guard let n = dayNumber(day) else { return day }
        return dayKey(n + offset)
    }

    /// Days since 1970-01-01 of a "yyyy-MM-dd" key (proleptic Gregorian), nil when the key is not one.
    public static func dayNumber(_ day: String) -> Int? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func dayKey(_ number: Int) -> String {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}
