import Foundation
import StrandAnalytics

/// Holds a value that advances often (once per heart-rate packet) in memory and decides when it reaches
/// storage. A changed value is handed back for writing at most once per `interval`; an urgent one at once;
/// `flush` hands back whatever is outstanding, for leaving the foreground or ending the process.
///
/// Written for the stress check-in: its detector state advanced about once a second and every step went to
/// `UserDefaults`, which woke every `@AppStorage` reader and redrew all tabs with it (measured on an iPhone,
/// 2026-12-03). The owner's rule (2026-12-03, Q14): keep it in memory, store it at most once a minute, when
/// the app leaves the foreground and immediately after a notification.
///
/// Pure: the caller does the writing, so the rule is tested here without a store.
public struct ThrottledPersistence<Value: Equatable> {
    /// The shortest gap between two writes that are not urgent.
    public let interval: TimeInterval
    /// The latest value, written or not. Readers use this one.
    public private(set) var value: Value
    /// What storage holds, as far as this keeper knows.
    public private(set) var persisted: Value
    /// When the current minute began; nil until the first value after a launch.
    private var windowStart: Date?

    public init(loaded: Value, interval: TimeInterval) {
        value = loaded
        persisted = loaded
        self.interval = interval
    }

    /// Takes the next value and returns it when it should be written now, or nil when it stays in memory.
    ///
    /// The first value after a launch starts the minute rather than writing. An unchanged value is never
    /// handed back. A clock set back counts as a full interval, so it cannot hold the next write off until it
    /// has caught up.
    public mutating func advance(to next: Value, urgent: Bool, at now: Date) -> Value? {
        value = next
        guard let windowStart else {
            self.windowStart = now
            return urgent ? flush(at: now) : nil
        }
        if urgent || abs(now.timeIntervalSince(windowStart)) >= interval { return flush(at: now) }
        return nil
    }

    /// Returns the outstanding value to write now, or nil when storage already holds it. Starts a new minute.
    public mutating func flush(at now: Date) -> Value? {
        windowStart = now
        guard value != persisted else { return nil }
        persisted = value
        return value
    }
}

extension ThrottledPersistence: Sendable where Value: Sendable {}

/// The stress check-in's use of `ThrottledPersistence`.
public enum StressStatePersistence {
    /// At most one ordinary write a minute (Q14).
    public static let interval: TimeInterval = 60

    public static func make(loaded: StressOnsetDetector.State) -> ThrottledPersistence<StressOnsetDetector.State> {
        ThrottledPersistence(loaded: loaded, interval: interval)
    }
}

extension ThrottledPersistence where Value == StressOnsetDetector.State {
    /// A state that carries a new nudge is written at once, so a relaunch cannot repeat the nudge.
    public mutating func advance(to next: Value, at now: Date) -> Value? {
        advance(to: next, urgent: next.lastFireAt != persisted.lastFireAt, at: now)
    }
}
