import Foundation

/// A copied session plan and its recorded transitions. It never changes workout scoring or auto-ends capture.
public struct WorkoutGuidance: Codable, Equatable, Sendable {
    public struct Phase: Codable, Equatable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case warmup, work, recovery, cooldown }
        public let id: UUID
        public var kind: Kind
        public var seconds: Double?
        public var meters: Double?
        /// The heart-rate zone (1 to 5) the phase aims for (Training Load plan Q41), nil without one. The zone
        /// coach takes it over at the phase's start, so its cues say when the wearer is above or below it.
        public var targetZone: Int?
        /// The pace range the phase aims for (Training Load plan §9.3 Paket 3, pace targets per phase), in seconds per
        /// kilometre, nil without one. `WorkoutPaceCoach` says "faster" or "slower" when the wearer stays outside it.
        public var targetPace: PaceTarget?
        /// A phase that ends once the pulse falls to this many beats per minute (interval templates, owner
        /// 2026-12-12), with `seconds` as its longest time; nil for a phase that ends by time or distance alone.
        public var untilBpm: Int?

        public init(kind: Kind, seconds: Double? = nil, meters: Double? = nil, targetZone: Int? = nil,
                    targetPace: PaceTarget? = nil, untilBpm: Int? = nil) {
            id = UUID(); self.kind = kind; self.seconds = seconds; self.meters = meters
            self.targetZone = targetZone.flatMap { (1...5).contains($0) ? $0 : nil }
            self.targetPace = targetPace.flatMap { $0.isValid ? $0 : nil }
            self.untilBpm = untilBpm.flatMap { (60...200).contains($0) ? $0 : nil }
        }

        public var isValid: Bool {
            if let z = targetZone, !(1...5).contains(z) { return false }
            if let p = targetPace, !p.isValid { return false }
            if let b = untilBpm, !(60...200).contains(b) || seconds == nil { return false }
            if let seconds { return meters == nil && seconds.isFinite && (1...86400).contains(seconds) }
            if let meters { return meters.isFinite && (10...100000).contains(meters) }
            return false
        }
    }

    /// A pace range in seconds per kilometre, fastest first.
    public struct PaceTarget: Codable, Equatable, Sendable {
        public let fastSecPerKm: Double
        public let slowSecPerKm: Double
        public init(fastSecPerKm: Double, slowSecPerKm: Double) {
            self.fastSecPerKm = fastSecPerKm; self.slowSecPerKm = slowSecPerKm
        }
        /// Between 2:00 and 20:00 per kilometre, fastest not slower than slowest.
        public var isValid: Bool {
            fastSecPerKm.isFinite && slowSecPerKm.isFinite && (120...1200).contains(fastSecPerKm)
                && (120...1200).contains(slowSecPerKm) && fastSecPerKm <= slowSecPerKm
        }
    }

    public struct Transition: Codable, Equatable, Sendable {
        public let phaseIndex: Int
        public let activeSeconds: Double
        public let recordedMeters: Double
        public let skipped: Bool
    }

    public struct RecordedPhase: Equatable, Sendable, Identifiable {
        public let phase: Phase
        public let seconds: Double
        public let meters: Double
        public let skipped: Bool
        public let inProgress: Bool
        public var id: UUID { phase.id }
    }

    public private(set) var phases: [Phase]
    public private(set) var index = 0
    public private(set) var phaseStartedSeconds = 0.0
    public private(set) var phaseStartedMeters = 0.0
    public private(set) var transitions: [Transition] = []
    public var isComplete: Bool { index == phases.count }
    public var current: Phase? { phases.indices.contains(index) ? phases[index] : nil }
    public var requiresGPS: Bool { phases.contains { $0.meters != nil } }
    public var isValid: Bool {
        !phases.isEmpty && phases.count <= 64 && phases.allSatisfy(\.isValid)
            && Set(phases.map(\.id)).count == phases.count && (0...phases.count).contains(index)
            && phaseStartedSeconds.isFinite && phaseStartedSeconds >= 0
            && phaseStartedMeters.isFinite && phaseStartedMeters >= 0
            && transitions.count == index
            && transitions.enumerated().allSatisfy { offset, transition in
                transition.phaseIndex == offset
                    && transition.activeSeconds.isFinite && transition.activeSeconds >= 0
                    && transition.recordedMeters.isFinite && transition.recordedMeters >= 0
                    && (offset == 0 || (transition.activeSeconds >= transitions[offset - 1].activeSeconds
                        && transition.recordedMeters >= transitions[offset - 1].recordedMeters))
            }
            && phaseStartedSeconds == (transitions.last?.activeSeconds ?? 0)
            && phaseStartedMeters == (transitions.last?.recordedMeters ?? 0)
    }

    public init(phases: [Phase]) { self.phases = phases }

    /// A fresh copy of a phase with a new identity: the same kind, target, zone and pace.
    public static func copy(_ p: Phase) -> Phase {
        Phase(kind: p.kind, seconds: p.seconds, meters: p.meters, targetZone: p.targetZone, targetPace: p.targetPace,
              untilBpm: p.untilBpm)
    }

    /// A repetition block (Training Load plan Q41): the last `block` phases repeated until they appear `times`
    /// times in all ("6 × 400 m fast, 200 m easy"), each copy with its own identity, never past 64 phases.
    public static func repeated(_ phases: [Phase], block: Int, times: Int) -> [Phase] {
        guard block > 0, block <= phases.count, times > 1 else { return phases }
        let unit = Array(phases.suffix(block))
        var out = phases
        for _ in 1..<times {
            guard out.count + unit.count <= 64 else { break }
            out += unit.map(copy)
        }
        return out
    }

    /// Active time advances timed phases. Missing GPS stalls distance phases, never converts them to time.
    /// A pulse phase ends at the first reading at or below its pulse, or at its longest time; without a reading it
    /// runs to that time.
    @discardableResult
    public mutating func update(seconds: Double, meters: Double, distanceFresh: Bool, paused: Bool,
                                heartRate: Int? = nil) -> Bool {
        guard isValid, !paused, seconds.isFinite, seconds >= phaseStartedSeconds,
              meters.isFinite, meters >= phaseStartedMeters else { return false }
        let originalIndex = index
        while let phase = current {
            if let target = phase.untilBpm, let bpm = heartRate, bpm > 0, bpm <= target, index == originalIndex,
               seconds - phaseStartedSeconds >= Self.pulsePhaseMinimumSeconds {
                advance(seconds: seconds, meters: meters, skipped: false)
            } else if let duration = phase.seconds, seconds - phaseStartedSeconds >= duration {
                advance(seconds: phaseStartedSeconds + duration, meters: meters, skipped: false)
            } else if let length = phase.meters, distanceFresh, meters - phaseStartedMeters >= length {
                // Only measured distance is counted; no crossing time is fabricated across a gap.
                advance(seconds: seconds, meters: meters, skipped: false)
            } else { break }
        }
        return index != originalIndex
    }

    @discardableResult
    public mutating func skip(seconds: Double, meters: Double) -> Bool {
        guard isValid, current != nil, seconds.isFinite, seconds >= phaseStartedSeconds,
              meters.isFinite, meters >= phaseStartedMeters else { return false }
        advance(seconds: seconds, meters: meters, skipped: true)
        return true
    }

    /// A pulse phase runs at least this long, so a pulse that was already low when it began does not skip it.
    public static let pulsePhaseMinimumSeconds = 10.0
    /// What "Longer" adds to the running phase: thirty seconds to a timed phase, one hundred metres to a distance.
    public static let extendSeconds = 30.0
    public static let extendMeters = 100.0

    /// Makes the running phase longer by `extendSeconds` or `extendMeters`, never past the phase limits.
    @discardableResult
    public mutating func extendCurrent() -> Bool {
        guard isValid, phases.indices.contains(index) else { return false }
        var p = phases[index]
        if let s = p.seconds { p.seconds = min(86400, s + Self.extendSeconds) }
        else if let m = p.meters { p.meters = min(100000, m + Self.extendMeters) }
        else { return false }
        phases[index] = p
        return true
    }

    /// The 3-2-1 before a timed phase ends (owner 2026-12-12: voice and phone count down, the strap buzzes at the
    /// change): the whole seconds left when three or fewer remain, nil otherwise and for distance and pulse phases.
    public func countdown(seconds: Double, meters: Double) -> Int? {
        guard let current, current.meters == nil, current.untilBpm == nil, current.seconds != nil,
              let left = remaining(seconds: seconds, meters: meters), left > 0, left <= 3 else { return nil }
        return Int(left.rounded(.up))
    }

    public func remaining(seconds: Double, meters: Double) -> Double? {
        guard let current, seconds.isFinite, meters.isFinite else { return nil }
        if let duration = current.seconds { return max(0, duration - (seconds - phaseStartedSeconds)) }
        return current.meters.map { max(0, $0 - (meters - phaseStartedMeters)) }
    }

    /// Actual phase history, not the future template targets. Zero-duration skips remain explicit.
    public func recordedPhases(seconds: Double, meters: Double) -> [RecordedPhase] {
        guard isValid, seconds.isFinite, seconds >= phaseStartedSeconds,
              meters.isFinite, meters >= phaseStartedMeters else { return [] }
        var result: [RecordedPhase] = []
        var previousSeconds = 0.0
        var previousMeters = 0.0
        for transition in transitions {
            result.append(RecordedPhase(phase: phases[transition.phaseIndex],
                seconds: transition.activeSeconds - previousSeconds, meters: transition.recordedMeters - previousMeters,
                skipped: transition.skipped, inProgress: false))
            previousSeconds = transition.activeSeconds
            previousMeters = transition.recordedMeters
        }
        if let current, seconds > phaseStartedSeconds {
            result.append(RecordedPhase(phase: current, seconds: seconds - phaseStartedSeconds,
                meters: meters - phaseStartedMeters, skipped: false, inProgress: true))
        }
        return result
    }

    /// Optimistic guard: a phase transition during editing must not redirect an edit onto the new phase.
    @discardableResult
    public mutating func replaceUpcoming(expectedCurrentID: UUID, phases future: [Phase]) -> Bool {
        guard isValid, current?.id == expectedCurrentID, future.allSatisfy(\.isValid), index + 1 + future.count <= 64 else { return false }
        let replacement = Array(phases.prefix(index + 1)) + future
        guard Set(replacement.map(\.id)).count == replacement.count else { return false }
        phases = replacement
        return true
    }

    private mutating func advance(seconds: Double, meters: Double, skipped: Bool) {
        transitions.append(Transition(phaseIndex: index, activeSeconds: seconds, recordedMeters: meters, skipped: skipped))
        index += 1
        phaseStartedSeconds = seconds
        phaseStartedMeters = meters
    }
}
