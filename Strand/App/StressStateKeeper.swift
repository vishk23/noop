import Foundation
import StrandAnalytics
import StrandCore

/// Holds the stress check-in's detector state in memory and decides when it reaches the preferences.
///
/// The detector advances on every R-R packet, about once a second. Writing each step to `UserDefaults` woke every
/// `@AppStorage` reader and redrew all tabs with it (measured on an iPhone, 2026-12-03). The rule itself lives in
/// the core (`ThrottledPersistence`, tested there): a changed state is written at most once a minute; one that
/// carries a nudge is written at once, so a relaunch cannot repeat it; leaving the app writes whatever is
/// outstanding.
struct StressStateKeeper {
    static let interval: TimeInterval = StressStatePersistence.interval

    private var persistence: ThrottledPersistence<StressOnsetDetector.State>
    private let save: (StressOnsetDetector.State) -> Void

    /// The latest state, written or not; the detector reads this one.
    var state: StressOnsetDetector.State { persistence.value }

    init(load: () -> StressOnsetDetector.State = BiofeedbackPrefs.loadStressState,
         save: @escaping (StressOnsetDetector.State) -> Void = BiofeedbackPrefs.saveStressState) {
        persistence = StressStatePersistence.make(loaded: load())
        self.save = save
    }

    mutating func advance(to next: StressOnsetDetector.State, at now: Date) {
        if let due = persistence.advance(to: next, at: now) { save(due) }
    }

    mutating func flush(at now: Date) {
        if let due = persistence.flush(at: now) { save(due) }
    }
}
