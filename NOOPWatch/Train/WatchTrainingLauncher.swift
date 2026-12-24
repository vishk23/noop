import Foundation
import Observation
import AppIntents
import StrandTraining
import StrandWatchLink

// MARK: - WatchTrainingLauncher — one place that starts a workout
//
// The Training page, the Action button and Siri all start a workout through here, so "start the planned
// workout" means the same thing from each, and the last thing started can be started again.

/// The last workout started on the watch, so the Action button can start it again.
struct WatchLastWorkout: Codable, Equatable {
    enum Kind: String, Codable { case routines, free, cardio }
    var kind: Kind
    var routineIds: [UUID]
    var sportId: String?
    var outdoor: Bool
}

/// Something planned for today: a routine, a cardio sport, or only a title the phone named.
struct WatchPlannedItem: Identifiable {
    enum Target {
        case routine(TrainingRoutine)
        case cardio(WatchCardioSport)
        case unavailable
    }

    var id: String
    var title: String
    var symbol: String
    var at: Date?
    var target: Target
}

@Observable
final class WatchTrainingLauncher {
    static let shared = WatchTrainingLauncher()

    /// The wearer asked for the workout list (the Action button with nothing to start). The page deck
    /// turns to Training while this is set; the Training page clears it.
    var wantsTrainingPage = false

    @ObservationIgnored private let defaults = UserDefaults.standard
    private static let lastKey = "noop.watch.lastWorkout"

    var last: WatchLastWorkout? {
        guard let data = defaults.data(forKey: Self.lastKey) else { return nil }
        return try? JSONDecoder().decode(WatchLastWorkout.self, from: data)
    }

    private func remember(_ value: WatchLastWorkout) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: Self.lastKey) }
    }

    /// True while a workout recorded or logged on the watch is running or showing its summary.
    var hasSessionOnScreen: Bool {
        let strength = WatchStrengthSessionModel.shared
        let workout = WatchWorkoutSession.shared
        return strength.draft != nil || strength.finished != nil
            || (workout.descriptor?.purpose == .cardio && workout.isBusy)
            || (workout.descriptor?.purpose == .cardio && (workout.phase == .denied || workout.phase == .unavailable))
    }

    // MARK: Starting

    func startRoutines(_ routines: [TrainingRoutine]) {
        guard !hasSessionOnScreen else { return }
        let link = WatchLink.shared
        WatchStrengthSessionModel.shared.start(routines: routines, pack: link.trainingPack,
                                               unit: link.trainingPack?.settings.weightUnit ?? link.bundle?.profile?.weightUnit)
        remember(WatchLastWorkout(kind: routines.isEmpty ? .free : .routines, routineIds: routines.map(\.id),
                                  sportId: nil, outdoor: false))
    }

    func startFree() { startRoutines([]) }

    func startCardio(_ sport: WatchCardioSport, outdoor: Bool) {
        guard !hasSessionOnScreen, !WatchStrengthSessionModel.shared.isFinishing else { return }
        let workout = WatchWorkoutSession.shared
        guard !workout.isBusy || workout.phase == .saved else { return }
        workout.start(sport.descriptor(outdoor: outdoor))
        WatchSportListStore.shared.markUsed(sport.id)
        remember(WatchLastWorkout(kind: .cardio, routineIds: [], sportId: sport.id, outdoor: outdoor))
    }

    /// Starts a Studio session guided step by step (`WatchGuidedSessionModel`) inside a cardio recording of its
    /// sport, so the workout is saved and reaches the phone like any cardio session. Not remembered as the last
    /// workout: the plan names the session, not the watch.
    func startGuided(_ session: StudioSession) {
        guard !hasSessionOnScreen, !WatchStrengthSessionModel.shared.isFinishing else { return }
        let workout = WatchWorkoutSession.shared
        guard !workout.isBusy || workout.phase == .saved else { return }
        let pack = WatchLink.shared.trainingPack
        let descriptor = WatchGuidedSessionModel.descriptor(for: session, sports: WatchCardioSport.available(pack: pack))
        WatchGuidedSessionModel.shared.begin(session, profile: pack?.athleteProfile, descriptorId: descriptor.id)
        workout.start(descriptor)
    }

    /// Today's Studio endurance sessions the watch can guide, from the phone's pack.
    static func guidedToday(pack: WatchTrainingPack?, now: Date = Date()) -> [StudioSession] {
        pack?.studioSessions(on: WatchWrite.dayKey(for: now)) ?? []
    }

    /// Starts the first thing planned today that the watch can start. False when nothing is.
    @discardableResult
    func startPlanned() -> Bool {
        let link = WatchLink.shared
        for item in Self.planned(bundle: link.bundle, pack: link.trainingPack) {
            switch item.target {
            case .routine(let routine):
                startRoutines([routine])
                return true
            case .cardio(let sport):
                startCardio(sport, outdoor: sport.isOutdoor)
                return true
            case .unavailable:
                continue
            }
        }
        return false
    }

    /// Starts the last workout again. False when there is none, or its routine is gone.
    @discardableResult
    func startLast() -> Bool {
        guard let last else { return false }
        let pack = WatchLink.shared.trainingPack
        switch last.kind {
        case .free:
            startFree()
        case .routines:
            let routines = last.routineIds.compactMap { id in pack?.routines.first { $0.id == id } }
            guard !routines.isEmpty else { return false }
            startRoutines(routines)
        case .cardio:
            guard let sport = WatchCardioSport.available(pack: pack).first(where: { $0.id == last.sportId })
            else { return false }
            startCardio(sport, outdoor: last.outdoor)
        }
        return true
    }

    /// The Action button / Siri: start what was asked, falling back to the list.
    func handle(_ choice: WatchWorkoutStartChoice) {
        guard !hasSessionOnScreen else {
            wantsTrainingPage = true
            return
        }
        // A started workout shows on the Training page; with nothing to start, the list is there.
        switch choice {
        case .planned: if !startPlanned() { startLast() }
        case .last: if !startLast() { startPlanned() }
        case .choose: break
        }
        wantsTrainingPage = true
    }

    // MARK: Planned today

    /// Today's plan as the phone sent it: its next session first, then the routines planned today.
    static func planned(bundle: WatchStateBundle?, pack: WatchTrainingPack?) -> [WatchPlannedItem] {
        var items: [WatchPlannedItem] = []
        var seen = Set<UUID>()
        let today = WatchWrite.dayKey(for: Date())
        if let next = bundle?.nextSession, bundle?.day == today || next.at.map(Calendar.current.isDateInToday) == true {
            let target: WatchPlannedItem.Target
            if let id = next.routineId, let routine = pack?.routines.first(where: { $0.id == id }) {
                target = .routine(routine)
                seen.insert(id)
            } else if let key = next.sportKey,
                      let sport = WatchCardioSport.available(pack: pack).first(where: { $0.id == key }) {
                target = .cardio(sport)
            } else {
                target = .unavailable
            }
            items.append(WatchPlannedItem(id: "next", title: next.title, symbol: next.symbol, at: next.at,
                                          target: target))
        }
        for id in pack?.plannedRoutineIds ?? [] where !seen.contains(id) {
            guard let routine = pack?.routines.first(where: { $0.id == id }) else { continue }
            seen.insert(id)
            items.append(WatchPlannedItem(id: id.uuidString, title: routine.title, symbol: "dumbbell.fill", at: nil,
                                          target: .routine(routine)))
        }
        return items
    }
}

// MARK: - App Intent (Action button, Siri, Shortcuts)

/// What the Action button starts.
enum WatchWorkoutStartChoice: String, AppEnum {
    case planned, last, choose

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .planned: "Planned today",
        .last: "Last workout",
        .choose: "Choose a workout",
    ]
}

/// Starts today's planned workout (or the last one) on the watch, or opens the workout list. Assign it
/// to the Action button on Apple Watch Ultra through Shortcuts.
struct StartNOOPWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start NOOP Workout"
    static let description = IntentDescription("Start today's planned workout, the last one, or open the list.")
    static let openAppWhenRun = true

    @Parameter(title: "Workout", default: .planned)
    var choice: WatchWorkoutStartChoice

    init() {}

    init(choice: WatchWorkoutStartChoice) {
        self.choice = choice
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchTrainingLauncher.shared.handle(choice)
        return .result()
    }
}
