import Foundation

/// What the Forge Today page reads again for each cause, and whether it first waits for a burst of changes to
/// settle (code-health report 2026-12-08, item 5). A change of the page's data and a return to the foreground go
/// through one wait, so a return that also moves the data reads once. The coach's Momentum words change only the
/// Momentum feed, which the page lays over the rows it already read.
///
/// Analysis migration required: no. When a screen reads, not what any stored value means.
public enum ForgeTodayReload {
    public enum Cause: Equatable, Sendable {
        /// Something the page shows moved: the day list, today's row, the coach transcript, a refresh.
        case dataChanged
        /// The app came back to the foreground.
        case returnedToForeground
        /// The coach's words for today's Momentum rows were stored (`MomentumWords`).
        case momentumWordsStored
    }

    public enum Scope: Equatable, Sendable {
        /// Every read of the page.
        case everything
        /// The Momentum feed only, over the rows of the last full read.
        case momentumFeed
    }

    /// How long a reload waits for the page's transition and the rest of a burst of changes.
    public static let settle: Duration = .milliseconds(300)

    /// The wait before reading, or nil to read at once: the first load and the Momentum words do not wait.
    public static func wait(before cause: Cause, loaded: Bool) -> Duration? {
        switch cause {
        case .dataChanged, .returnedToForeground: return loaded ? settle : nil
        case .momentumWordsStored: return nil
        }
    }

    public static func scope(for cause: Cause) -> Scope {
        switch cause {
        case .dataChanged, .returnedToForeground: return .everything
        case .momentumWordsStored: return .momentumFeed
        }
    }
}
