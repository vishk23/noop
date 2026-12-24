import Foundation

/// Sessions that take turns rather than days: StrongLifts 5×5 and Greyskull LP run A, B, A one week and B, A, B the
/// next, because session two follows session one whatever the weekday. A repeating week cannot say that, so a plan
/// with a rotation names its order here and `TrainingPlan` asks this which session a training day holds.
///
/// A missed session is not skipped: the next training day gets it, as both programmes say. The count therefore
/// starts from the last session actually logged from the rotation, not from the calendar.
///
/// Analysis migration required: no. It decides what a coming day holds; nothing derived is stored.
public struct TrainingRotation: Codable, Equatable, Sendable {
    /// The plan the rotation belongs to.
    public let programId: UUID
    /// The sessions in the order they take turns.
    public let routineIds: [UUID]
    /// The weekdays the plan trains on.
    public let trainingDays: Set<TrainingWeekday>
    /// The newest session logged from the rotation and its day, nil before the first.
    public var lastDone: UUID?
    public var lastDoneDay: String?
    /// The day the plan was read on; a training day before it that was not logged was missed and does not count.
    public var today: String

    public init(programId: UUID, routineIds: [UUID], trainingDays: Set<TrainingWeekday>, lastDone: UUID? = nil,
                lastDoneDay: String? = nil, today: String) {
        self.programId = programId; self.routineIds = routineIds; self.trainingDays = trainingDays
        self.lastDone = lastDone; self.lastDoneDay = lastDoneDay; self.today = today
    }

    /// The session `day` holds, or nil to leave the weekly schedule as it is (a day before today that was not the
    /// last logged one, or a weekday the plan does not train on).
    public func routine(on day: String) -> UUID? {
        guard !routineIds.isEmpty, trainingDays.contains(PlannedWeek.weekday(of: day)) else { return nil }
        if let lastDoneDay, day == lastDoneDay { return lastDone }
        guard day >= today else { return nil }
        var from = today
        if let lastDoneDay, lastDoneDay >= today { from = PlannedWeek.addDays(lastDoneDay, 1) }
        guard day >= from else { return nil }
        var between = 0
        var cursor = from
        while cursor < day {
            if trainingDays.contains(PlannedWeek.weekday(of: cursor)) { between += 1 }
            cursor = PlannedWeek.addDays(cursor, 1)
        }
        let next = lastDone.flatMap { routineIds.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        return routineIds[(next + between) % routineIds.count]
    }

    /// The rotation of a plan, from its stored order and the sessions logged since it began. `logged` are the
    /// routine ids and day of each logged session, any order.
    public static func of(_ program: TrainingProgram, logged: [(day: String, routineIds: [UUID])],
                          today: String) -> TrainingRotation? {
        guard let order = program.origin.rotation, order.count > 1 else { return nil }
        let days = Set(program.schedule.filter { !$0.value.isEmpty }.keys)
        let own = Set(order)
        let newest = logged
            .compactMap { entry -> (String, UUID)? in
                entry.routineIds.first(where: own.contains).map { (entry.day, $0) }
            }
            .max { $0.0 < $1.0 }
        return TrainingRotation(programId: program.id, routineIds: order, trainingDays: days,
                                lastDone: newest?.1, lastDoneDay: newest?.0, today: today)
    }
}
