import Foundation
import StrandTraining

// The rules of the Training Studio's way in (the start sheet, the proven systems, the import page and a draft's
// review), moved out of the iPhone's views (2026-12-11) so Android's `studio.entry.*` start ops run the same code
// instead of a second copy. The views draw; what they show is decided here.
//
// Analysis migration required: no.

/// The proven systems' lines and the import page's rules.
enum StudioStartLogic {
    /// The systems of one area in the list's order, empty areas left out (`StudioSystem.Area` order).
    static func areas() -> [(area: StudioSystem.Area, systems: [StudioSystem])] {
        StudioSystem.Area.allCases.compactMap { area in
            let systems = StudioSystems.all.filter { $0.area == area }
            return systems.isEmpty ? nil : (area, systems)
        }
    }

    /// "12 weeks · 3 days · 2:30 h": a system's figures as its row says them.
    static func summary(_ system: StudioSystem) -> String {
        String(localized: "\(system.weeks) weeks · \(system.sessionsPerWeek) days · \(StudioSystemText.hours(system.weeklyMinutes))")
    }

    /// One column of a system's usual week.
    struct Day: Hashable {
        let weekday: TrainingWeekday
        let minutes: Int
        /// The column's VoiceOver line: the day and its minutes, or that it is a rest day.
        let label: String
    }

    /// The system's usual week from the wearer's first weekday, seven columns.
    static func week(_ system: StudioSystem, start: TrainingWeekStart) -> [Day] {
        let order: [TrainingWeekday] = start == .sunday
            ? [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
            : TrainingWeekday.allCases
        return order.map { day in
            let minutes = system.days.first { $0.weekday == day }?.minutes ?? 0
            let label = minutes > 0 ? "\(StudioWeekdayText.short(day)), \(String(localized: "\(minutes) min"))"
                                    : "\(StudioWeekdayText.short(day)), \(String(localized: "Rest day"))"
            return Day(weekday: day, minutes: minutes, label: label)
        }
    }

    /// The fewest characters an imported plan needs before it goes to the coach.
    static let importMinimum = 20

    /// Whether the import text may go to the coach: long enough, and nothing is still being read.
    static func canImport(_ text: String, reading: Bool) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count >= importMinimum && !reading
    }

    /// The import text after a photo or PDF was read: the read text added below what is there, or nil when nothing
    /// was found in it (the page then says so and keeps its text).
    static func appended(_ text: String, read: String) -> String? {
        let trimmed = read.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return text.isEmpty ? trimmed : text + "\n\n" + trimmed
    }
}

/// A draft's review: what the engine adjusted and the message that hands the taken critiques to the coach.
enum StudioDraftLogic {
    /// The findings the review lists: everything but notes, at most six.
    static func shown(_ findings: [StudioFinding]) -> [StudioFinding] {
        Array(findings.filter { $0.severity != .info }.prefix(6))
    }

    /// The message asking the coach to apply the critiques the wearer took; nil while none is taken.
    static func askMessage(_ plan: StudioPlan) -> String? {
        let picked = plan.critiques.filter(\.accepted).map(\.recommendation)
        guard !picked.isEmpty else { return nil }
        return String(localized: "Please change the draft \"\(plan.title)\" to follow your suggestions: \(picked.joined(separator: "; ")).")
    }
}
