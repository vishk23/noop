import Foundation
import StrandAnalytics
import StrandCore
import StrandTraining
import WhoopStore

/// The one plan and the one training week for the Android screens (Training Load plan Q76): `plan.week` (the
/// `PlannedWeek`), the dated entries of the run and walk plans (`plan.day.*`), and `training.week` (the
/// `TrainingWeek` the week strip and the coming-load calendar share). The coach's entries change through the plan
/// book's own `coach.plan.*` operations, which keep `CoachPlanStore` and its rows together.
enum CoreTrainingWeek {
    struct PlannedDayWire: Codable {
        var id: String, day: String, source: String, intent: String, family: String?, title: String
        var routineId: String?, durationMin: Int?, zone: Int?, status: String, movedFrom: String?
        var skipReason: String?, createdAt: Int, updatedAt: Int

        init(_ e: PlannedDay) {
            id = e.id; day = e.day; source = e.source.rawValue; intent = e.intent.rawValue
            family = e.family?.rawValue; title = e.title; routineId = e.routineId?.uuidString
            durationMin = e.durationMin; zone = e.zone; status = e.status.rawValue; movedFrom = e.movedFrom
            skipReason = e.skipReason; createdAt = e.createdAt; updatedAt = e.updatedAt
        }
    }

    struct DayWire: Encodable {
        var day: String, weekday: Int, isRestOverride: Bool, items: [PlannedDayWire], primaryId: String?
        var trainingForDiet: Bool
    }

    struct WeekWire: Encodable {
        var start: String, weekStart: String, days: [DayWire]
    }

    static func weekStart(_ args: [String: Any]) -> TrainingWeekStart {
        if let n = (args["firstWeekday"] as? NSNumber)?.intValue { return TrainingWeekStart(firstWeekday: n) }
        return TrainingWeekStart.resolve(stored: args["weekStartsOn"] as? String)
    }

    /// `plan.week`: the planned week containing `day` (default today), honouring the week start.
    static func plannedWeek(_ args: [String: Any], store: WhoopStore, now: Date = Date()) async -> WeekWire {
        let start = weekStart(args)
        let day = (args["day"] as? String).flatMap { PlannedWeek.dayNumber($0) == nil ? nil : $0 }
            ?? StoreReader.localDayKey(now)
        let first = PlannedWeek.weekStart(containing: day, weekStart: start)
        let plan = (try? await store.trainingPlan(weekStartsOn: start)) ?? TrainingPlan()
        let kinds = Dictionary(((try? await store.trainingPrograms()) ?? []).map { ($0.id, $0.kind) },
                               uniquingKeysWith: { first, _ in first })
        let entries = (try? await store.plannedDays(from: first, to: PlannedWeek.addDays(first, 6))) ?? []
        let ts = Int(now.timeIntervalSince1970)
        let workouts = (try? await store.nativeWorkouts(from: ts - 21 * 86_400, to: ts + 21 * 86_400)) ?? []
        let week = PlannedWeek.resolve(containing: day, weekStart: start, plan: plan, programKinds: kinds,
                                       entries: entries, workouts: workouts,
                                       today: StoreReader.localDayKey(now))
        return wire(week, today: StoreReader.localDayKey(now))
    }

    static func wire(_ week: PlannedWeek, today: String) -> WeekWire {
        WeekWire(start: week.start, weekStart: week.weekStart.rawValue, days: week.days.map { d in
            DayWire(day: d.day, weekday: d.weekday.rawValue, isRestOverride: d.isRestOverride,
                    items: d.items.map(PlannedDayWire.init), primaryId: d.primary?.id,
                    trainingForDiet: d.countsForDiet(today: today))
        })
    }

    /// `plan.day.list`: stored entries from `from` through `to`, optionally of one source.
    static func list(_ args: [String: Any], store: WhoopStore) async -> [PlannedDayWire] {
        let from = args["from"] as? String ?? "0000-01-01"
        let to = args["to"] as? String ?? "9999-12-31"
        let source = (args["source"] as? String).flatMap(PlannedDay.Source.init(rawValue:))
        return ((try? await store.plannedDays(from: from, to: to, source: source)) ?? []).map(PlannedDayWire.init)
    }

    /// The sources `plan.day.save` and `plan.day.delete` write. A routine is placed by the plan, never stored; a
    /// coach entry changes through `coach.plan.*` so the plan book and its rows never part.
    static let writableSources: Set<PlannedDay.Source> = [.runPlan, .walkPlan]

    /// The statuses a run- or walk-plan entry can be given. `proposed` and `declined` belong to the coach's
    /// suggestions, which these planners never make.
    static let writableStatuses: Set<PlannedDay.Status> = [.planned, .done, .skipped, .moved]

    /// `plan.day.save`: writes one run- or walk-plan entry (a new id when none is given). Nil when refused, which
    /// includes a status outside `writableStatuses`. Moving an open entry to another day makes it `.moved`, with
    /// the day it was first planned for in `movedFrom`, unless the call sets a status itself.
    static func save(_ args: [String: Any], store: WhoopStore, now: Date = Date()) async -> PlannedDayWire? {
        guard let source = (args["source"] as? String).flatMap(PlannedDay.Source.init(rawValue:)),
              writableSources.contains(source),
              let day = args["day"] as? String, PlannedDay.dayIsValid(day) else { return nil }
        let id = (args["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
        let existing = try? await store.plannedDay(id: id)
        if let existing, !writableSources.contains(existing.source) { return nil }
        let asked: PlannedDay.Status?
        if let raw = args["status"] as? String {
            guard let s = PlannedDay.Status(rawValue: raw), writableStatuses.contains(s) else { return nil }
            asked = s
        } else {
            asked = nil
        }
        let movedDay = existing.map { $0.day != day } ?? false
        let status: PlannedDay.Status = asked
            ?? (movedDay && existing?.status.isOpen == true ? .moved : existing?.status ?? .planned)
        let stamp = Int(now.timeIntervalSince1970)
        let entry = PlannedDay(
            id: id, day: day, source: source,
            intent: (args["intent"] as? String).flatMap(PlannedDay.Intent.init(rawValue:)) ?? existing?.intent ?? .easy,
            family: (args["family"] as? String).flatMap(PlannedDay.Family.init(rawValue:)) ?? existing?.family,
            title: args["title"] as? String ?? existing?.title ?? "",
            durationMin: (args["durationMin"] as? NSNumber)?.intValue ?? existing?.durationMin,
            zone: (args["zone"] as? NSNumber)?.intValue ?? existing?.zone,
            status: status,
            movedFrom: existing.flatMap { $0.day != day ? ($0.movedFrom ?? $0.day) : $0.movedFrom },
            completionEvidence: args["completionEvidence"] as? String ?? existing?.completionEvidence,
            skipReason: args["skipReason"] as? String ?? existing?.skipReason,
            detail: args["detail"] as? String ?? existing?.detail,
            createdAt: existing?.createdAt ?? stamp, updatedAt: stamp)
        guard (try? await store.upsertPlannedDays([entry])) != nil else { return nil }
        return PlannedDayWire(entry)
    }

    /// `plan.day.delete`: removes one run- or walk-plan entry.
    static func delete(_ args: [String: Any], store: WhoopStore) async -> Bool {
        guard let id = args["id"] as? String, let existing = try? await store.plannedDay(id: id),
              writableSources.contains(existing.source) else { return false }
        return (try? await store.deletePlannedDays(ids: [id])) != nil
    }

    // MARK: - training.week

    struct SessionWire: Encodable {
        var id: String, day: String, lane: String, sport: String, startTs: Int, minutes: Int, load: Double?
    }

    struct TrainingDayWire: Encodable {
        var day: String, weekday: Int, isToday: Bool, isFuture: Bool, planned: [PlannedDayWire], primaryId: String?
        var done: [SessionWire], strengthLoad: Double?, cardioLoad: Double?, whoMinutes: Int?
    }

    struct UsualWire: Encodable {
        var lane: String, readingDay: String, band: String?, guardState: String
        var usualLowPerDay: Double?, usualHighPerDay: Double?, learningDay: Int?, learningDays: Int, phase: String?
    }

    struct EnoughWire: Encodable {
        var minutes: Int, everydayMinutes: Int, ratedMinutes: Int, minutesLow: Int, minutesHigh: Int
        var strengthDays: Int, strengthDaysLow: Int, isComplete: Bool, minutesToGo: Int, fromOwnGoal: Bool
    }

    struct TrainingWeekWire: Encodable {
        var start: String, weekStart: String, days: [TrainingDayWire], strength: UsualWire, cardio: UsualWire
        var enough: EnoughWire?
        /// The load calendar's words (`TrainingFlagshipText`), as the iPhone shows them.
        var calendar: CalendarWire
    }

    struct CalendarDayWire: Encodable {
        var strength: Double?
        var cardio: Double?
        var spoken: String
    }

    /// The calendar's words and its drawing (`LoadCalendarLayout`), so both apps draw the same week.
    struct CalendarWire: Encodable {
        var title, previous, next, strength, cardio, usual: String
        var learning: [String]
        var days: [CalendarDayWire]
        var usualLine: Double?
        var empty: String?
    }

    static func calendar(_ w: TrainingWeek) -> CalendarWire {
        typealias T = TrainingFlagshipText
        let learning = [w.strength, w.cardio].compactMap { u in
            u.learningDay.map { T.learning(lane: u.lane, day: $0, of: LaneEngine.learningDays) }
        }
        let layout = LoadCalendarLayout(w)
        return CalendarWire(title: T.calendarTitle(start: w.start, current: w.days.contains(where: \.isToday)), previous: T.previousWeek, next: T.nextWeek,
                            strength: T.strengthLane, cardio: T.cardioLane, usual: T.usualZone, learning: learning,
                            days: layout.days.map { CalendarDayWire(strength: $0.strength, cardio: $0.cardio,
                                                                    spoken: $0.spoken) },
                            usualLine: layout.usualLine, empty: layout.empty)
    }

    static func wire(_ w: TrainingWeek) -> TrainingWeekWire {
        func usual(_ u: TrainingWeek.LaneUsual) -> UsualWire {
            UsualWire(lane: u.lane.rawValue, readingDay: u.readingDay, band: u.band?.rawValue,
                      guardState: u.guardState.rawValue, usualLowPerDay: u.usualLowPerDay,
                      usualHighPerDay: u.usualHighPerDay, learningDay: u.learningDay,
                      learningDays: LaneEngine.learningDays, phase: u.phase?.rawValue)
        }
        return TrainingWeekWire(
            start: w.start, weekStart: w.weekStart.rawValue,
            days: w.days.map { d in
                TrainingDayWire(day: d.day, weekday: d.weekday.rawValue, isToday: d.isToday, isFuture: d.isFuture,
                                planned: d.planned.map(PlannedDayWire.init), primaryId: d.primary?.id,
                                done: d.done.map { SessionWire(id: $0.id, day: $0.day, lane: $0.lane.rawValue,
                                                               sport: WorkoutSource.localizedDisplaySport($0.sport),
                                                               startTs: $0.startTs, minutes: $0.minutes,
                                                               load: $0.load) },
                                strengthLoad: d.strengthLoad, cardioLoad: d.cardioLoad, whoMinutes: d.whoMinutes)
            },
            strength: usual(w.strength), cardio: usual(w.cardio),
            enough: w.enough.map { e in
                EnoughWire(minutes: e.equivalentMinutes, everydayMinutes: e.everydayMinutes, ratedMinutes: e.ratedMinutes,
                           minutesLow: e.target.minutesLow, minutesHigh: e.target.minutesHigh,
                           strengthDays: e.strengthDays, strengthDaysLow: e.target.strengthDaysLow,
                           isComplete: e.isComplete, minutesToGo: e.minutesToGo, fromOwnGoal: e.target.fromOwnGoal)
            }, calendar: calendar(w))
    }

    private static let cache = CardioLoadCache()

    /// `training.week`: the week `weekOffset` weeks from this one, read with the options `training.guidance` takes.
    static func trainingWeek(_ args: [String: Any], store: WhoopStore, reader: StoreReader,
                             now: Int = Int(Date().timeIntervalSince1970)) async -> TrainingWeekWire {
        let options = await CoreTrainingGuidance.options(args, store: store)
        let today = StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(now)))
        let from = StoreReader.localDayKey(Date(timeIntervalSince1970: TimeInterval(now - 30 * 86_400)))
        let days = await CoreRead.dailyRows(from: from, to: today, reader: reader)
        let week = await TrainingWeekReader.read(reader: reader, days: days, options: options,
                                                 weekOffset: (args["weekOffset"] as? NSNumber)?.intValue ?? 0,
                                                 now: now, cache: cache)
        return wire(week)
    }
}

extension PlannedDay {
    /// Whether a string is a "yyyy-MM-dd" day key.
    static func dayIsValid(_ day: String) -> Bool {
        day.count == 10 && PlannedWeek.dayNumber(day) != nil
    }
}
