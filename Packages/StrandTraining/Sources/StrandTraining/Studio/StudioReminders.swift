import Foundation

// MARK: - Training Studio: reminders of planned sessions
//
// One quiet note before a planned session (round-2 plan A.7), built on the implementation-intention idea: naming
// when and where one trains makes the session more likely to happen (Gollwitzer & Sheeran 2006). The wearer names a
// time per weekday and a place (`StudioIntention`, kept with the plan, so it is backed up and shared with Android);
// this file decides which notes the next days hold, and the platforms only word and schedule them. Off by default on
// the device; never a second note, never a "missed" note, no badge.
//
// Analysis migration required: no. Reminders read the plan's rows; nothing is derived or stored.

/// When and where the wearer means to train.
public struct StudioIntention: Codable, Equatable, Hashable, Sendable {
    /// Minutes after midnight, by weekday.
    public var times: [TrainingWeekday: Int]
    public var place: PlanIntent.Place?
    /// How long before the session the note comes.
    public var leadMinutes: Int

    public init(times: [TrainingWeekday: Int] = [:], place: PlanIntent.Place? = nil, leadMinutes: Int = 30) {
        self.times = times.filter { (0..<(24 * 60)).contains($0.value) }
        self.place = place
        self.leadMinutes = min(max(0, leadMinutes), 180)
    }
}

/// One note before one planned session.
public struct StudioReminder: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// "studio-remind:<rowId>", so rescheduling replaces rather than adds.
    public let id: String
    public let day: String
    /// When the note comes and when the session starts, minutes after midnight.
    public let minute: Int
    public let sessionMinute: Int
    public let sessionTitle: String
    public let minutes: Int?
    public let place: PlanIntent.Place?
}

public enum StudioReminders {
    public static let idPrefix = "studio-remind:"
    /// Quiet hours: no note before 07:00 or after 21:30.
    public static let earliestMinute = 7 * 60
    public static let latestMinute = 21 * 60 + 30

    /// The notes for the `days` days from `today` (today included): at most one a day, for the day's first open session
    /// of `plan`; none for a rest day, an answered row or a session without a time. A moved row counts on its new day.
    /// With `nowMinute`, a note of today whose time has passed is left out.
    public static func plan(rows: [PlannedDay], plan: StudioPlan, profile: AthleteProfile? = nil, today: String,
                            days: Int = 7, nowMinute: Int? = nil) -> [StudioReminder] {
        let end = StudioDay.add(today, max(0, days))
        let lead = plan.intention?.leadMinutes ?? StudioIntention().leadMinutes
        var byDay: [String: StudioReminder] = [:]
        for row in rows where StudioMaterialize.belongs(row, to: plan.id) && row.status.isOpen && row.intent != .rest
            && row.day >= today && row.day < end {
            guard let weekday = StudioDay.weekday(row.day),
                  let start = startMinute(row: row, weekday: weekday, plan: plan, profile: profile) else { continue }
            let fire = min(max(start - lead, earliestMinute), latestMinute)
            if row.day == today, let nowMinute, fire <= nowMinute { continue }
            let note = StudioReminder(id: idPrefix + row.id, day: row.day, minute: fire, sessionMinute: start,
                                      sessionTitle: row.title, minutes: row.durationMin, place: plan.intention?.place)
            if let held = byDay[row.day], (held.sessionMinute, held.id) <= (start, note.id) { continue }
            byDay[row.day] = note
        }
        return byDay.values.sorted { ($0.day, $0.minute) < ($1.day, $1.minute) }
    }

    /// The session's start: its own time, else the wearer's named time for the weekday, else the availability's
    /// preferred start, else the usual start the athlete model saw; nil when nothing names one.
    static func startMinute(row: PlannedDay, weekday: TrainingWeekday, plan: StudioPlan,
                            profile: AthleteProfile?) -> Int? {
        if let detail = row.detail?.data(using: .utf8),
           let session = try? JSONDecoder().decode(StudioSession.self, from: detail), let own = session.startMinute {
            return own
        }
        if let named = plan.intention?.times[weekday] { return named }
        if let preferred = plan.availability.days.first(where: { $0.weekday == weekday })?.preferredStart {
            return preferred
        }
        return profile?.usualStartByWeekday[weekday]
    }

    /// The time the reminder sheet shows first for a weekday, by the same chain without a session's own time.
    public static func suggestedTime(_ weekday: TrainingWeekday, plan: StudioPlan, profile: AthleteProfile?) -> Int? {
        plan.intention?.times[weekday]
            ?? plan.availability.days.first(where: { $0.weekday == weekday })?.preferredStart
            ?? profile?.usualStartByWeekday[weekday]
    }
}
