import Foundation
import StrandAnalytics
import WhoopStore

/// The words of interval templates and laps (owner 2026-12-12, "intervals in every workout"), shared with the Android
/// core so the start sheet, the template editor and a workout's laps read the same on both phones.
///
/// Analysis migration required: no.
enum IntervalText {
    /// A template's name: the built-ins' fixed names, today's Studio session with its title, else the wearer's own.
    static func name(_ t: IntervalTemplate) -> String {
        if t.id == "studio.today" { return String(localized: "Today's plan: \(t.name)") }
        guard let key = t.builtIn else { return t.name }
        switch key {
        case .fourByFour: return String(localized: "4 × 4 min")
        case .tenByOne: return String(localized: "10 × 1 min")
        case .thirtyThirty: return String(localized: "30/30 × 10")
        case .eightBy400: return String(localized: "8 × 400 m")
        case .tabata: return String(localized: "Tabata 8 × 20/10")
        case .pyramid: return String(localized: "Pyramid 1-2-3-2-1")
        }
    }

    /// One line under a template: how many work intervals and about how long, or that it needs GPS.
    static func summary(_ t: IntervalTemplate) -> String {
        let count = t.workCount
        if let seconds = t.plannedSeconds {
            let minutes = Int((seconds / 60).rounded())
            return String(localized: "\(count) intervals, about \(minutes) min")
        }
        return String(localized: "\(count) intervals, needs GPS for distance")
    }

    static var title: String { String(localized: "With intervals") }
    static var none: String { String(localized: "No intervals") }
    static var templatesTitle: String { String(localized: "Interval templates") }
    static var newTemplate: String { String(localized: "New template") }
    static var edit: String { String(localized: "Edit") }
    static var newTemplateName: String { String(localized: "My intervals") }
    static var builtInSection: String { String(localized: "Built in") }
    static var ownSection: String { String(localized: "Your templates") }
    static var needsGPS: String { String(localized: "Turn on Record route for distance intervals.") }
    static var longer: String { String(localized: "Longer") }
    static var skip: String { String(localized: "Skip") }
    static func untilPulse(_ bpm: Int) -> String { String(localized: "Until pulse \(bpm)") }

    // MARK: Editor

    static var warmup: String { GuidedWorkoutText.title(.warmup) }
    static var cooldown: String { GuidedWorkoutText.title(.cooldown) }
    static var work: String { String(localized: "Work") }
    static var recovery: String { String(localized: "Recovery") }
    static var addBlock: String { String(localized: "Add block") }
    static var removeBlock: String { String(localized: "Remove block") }
    static func repeats(_ n: Int) -> String { String(localized: "Repeats: \(n)") }
    static var endsBy: String { String(localized: "Ends by") }
    static var byTime: String { String(localized: "Time") }
    static var byDistance: String { String(localized: "Distance") }
    static var byPulse: String { String(localized: "Pulse") }
    static var zone: String { String(localized: "Zone") }
    static var noZone: String { String(localized: "No zone") }
    static func zoneNumber(_ z: Int) -> String { String(localized: "Zone \(z)") }
    static var maxTime: String { String(localized: "Longest time") }
    static var name: String { String(localized: "Name") }
    static var save: String { String(localized: "Save") }
    static var delete: String { String(localized: "Delete template") }
    static var copyToEdit: String { String(localized: "Built-in templates are copied before you change them.") }

    // MARK: Laps

    static var lapsTitle: String { String(localized: "Intervals") }
    static func lapTitle(_ kind: String) -> String {
        WorkoutGuidance.Phase.Kind(rawValue: kind).map(GuidedWorkoutText.title) ?? kind
    }

    /// "3:00 · 650 m", or "Skipped" for a phase ended before it began.
    static func lapLine(_ l: StoredWorkoutLap, imperial: Bool) -> String {
        if l.skipped && l.seconds < 1 { return String(localized: "Skipped") }
        let time = RunTimesText.time(l.seconds)
        guard l.meters >= 10 else { return time }
        let d = imperial ? l.meters / 1609.344 : l.meters
        let distance = imperial ? d.formatted(.number.precision(.fractionLength(2))) + " mi"
                                : Int(d.rounded()).formatted() + " m"
        return "\(time) · \(distance)"
    }
}
