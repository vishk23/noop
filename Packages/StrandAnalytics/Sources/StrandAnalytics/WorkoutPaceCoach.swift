import Foundation

/// Says "faster" or "slower" when the wearer stays outside the current phase's pace range (Training Load plan
/// §9.3 Paket 3, pace targets per phase). It is told the current speed each second; it speaks only after the pace
/// has been outside the range, by more than a small tolerance, for `holdSeconds`, and then at most once every
/// `repeatSeconds`, so a short hill or a crossing does not set it off. A missing or stale speed (no fresh GPS,
/// standing still) says nothing and starts the wait again, so it never speaks on a guess. Codable, so a host that
/// keeps it between calls (the Android core) carries it as data.
///
/// The tolerance (3 %), the wait (20 s) and the repeat (60 s) are NOOP's own round figures.
public struct WorkoutPaceCoach: Codable, Equatable, Sendable {
    public enum Cue: String, Codable, Sendable { case faster, slower }

    public static let tolerance = 0.03
    public static let holdSeconds = 20.0
    public static let repeatSeconds = 60.0

    /// The cue being waited on and since when (active seconds).
    public private(set) var pending: Cue?
    public private(set) var pendingSince: Double = 0
    /// When the coach last spoke (active seconds), nil before the first time.
    public private(set) var lastSpoken: Double?

    public init() {}

    /// The cue to speak now, if any, for a phase's `target` and the current speed in metres per second.
    public mutating func update(target: WorkoutGuidance.PaceTarget?, speedMps: Double?, seconds: Double) -> Cue? {
        guard let target, target.isValid, let speed = speedMps, speed.isFinite, speed > 0.3, seconds.isFinite else {
            pending = nil
            return nil
        }
        let pace = 1000 / speed
        let cue: Cue?
        if pace > target.slowSecPerKm * (1 + Self.tolerance) { cue = .faster }
        else if pace < target.fastSecPerKm * (1 - Self.tolerance) { cue = .slower }
        else { cue = nil }
        guard let cue else { pending = nil; return nil }
        if pending != cue { pending = cue; pendingSince = seconds; return nil }
        guard seconds - pendingSince >= Self.holdSeconds else { return nil }
        if let last = lastSpoken, seconds - last < Self.repeatSeconds { return nil }
        lastSpoken = seconds
        return cue
    }

    /// A new phase starts the wait from nothing, so the previous phase's pace does not carry over.
    public mutating func reset() { pending = nil; pendingSince = 0; lastSpoken = nil }
}
