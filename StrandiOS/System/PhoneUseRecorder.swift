import UIKit
import WhoopStore

/// Records the phone's unlocks and locks while NOOP runs, so the sleep detector can read the wearer as awake
/// while the phone was in use (`PhoneUse` in StrandAnalytics). iOS reports both only for a phone with a passcode
/// and only to a running app; NOOP runs in the background while the strap is connected, which covers the night.
/// The events stay in the on-device store like every other input.
@MainActor
final class PhoneUseRecorder {
    static let shared = PhoneUseRecorder()

    private var observers: [NSObjectProtocol] = []
    private weak var repo: Repository?

    /// Start observing. Calling it again does nothing.
    func start(repo: Repository) {
        guard observers.isEmpty else { return }
        self.repo = repo
        let center = NotificationCenter.default
        // Unlocked: protected data became readable again.
        observers.append(center.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.record(unlocked: true) }
        })
        // Locked: posted shortly before protected data closes, so the write still lands.
        observers.append(center.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.record(unlocked: false) }
        })
    }

    private func record(unlocked: Bool) {
        let ts = Int(Date().timeIntervalSince1970)
        guard let repo else { return }
        Task {
            guard let store = await repo.storeHandle() else { return }
            try? await store.recordPhoneUse(ts: ts, unlocked: unlocked)
        }
    }
}
