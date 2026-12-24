import Foundation
import StrandAnalytics

/// `workout.guide`: one second of a guided workout for Android, from the same `WorkoutGuidance` and
/// `WorkoutPaceCoach` the iPhone runs (Training Load plan §9.3 Paket 3: guided phases, pace targets per phase).
/// Android keeps the returned `guidance` and `coach` as opaque JSON and hands them back the next second; every
/// decision (when a phase ends, when to say faster or slower) and every word comes from here.
enum CoreWorkoutGuide {
    struct Output: Encodable {
        /// The state to keep, nil when there is no valid plan.
        var guidance: String?
        var coach: String
        /// True when this call moved to another phase; `announcement` is what to say then.
        var changed: Bool
        var announcement: String?
        /// A pace cue to say now, nil most seconds.
        var cue: String?
        var phaseTitle: String?
        var phaseIndex: Int
        var phaseCount: Int
        /// Seconds or metres left in the phase (`remainingIsMeters`), nil when complete.
        var remaining: Double?
        var remainingIsMeters: Bool
        var targetZone: Int?
        var paceText: String?
        var complete: Bool
        /// The pacer's goal and where the wearer stands against it, when a goal was given.
        var pacerTitle: String?
        var pacerGoal: String?
        var pacerLine: String?
        var pacerAhead: Double?
        /// 3, 2 or 1 in the last seconds of a timed phase, for the voice and the phone to count down.
        var countdown: Int? = nil
        /// True when a pulse phase is running: it ends once the pulse falls to `untilBpm`.
        var untilBpm: Int? = nil
        /// That pulse as the screen says it ("Until pulse 120").
        var untilLine: String? = nil
    }

    static func decode<T: Decodable>(_ type: T.Type, _ json: String?) -> T? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func encode<T: Encodable>(_ value: T) -> String {
        (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// `workout.repeatBlock`: the plan editor's repetition block (`WorkoutGuidance.repeated`), so Android repeats
    /// phases exactly as the iPhone does; phases in and out as the editor's JSON array.
    static func repeatBlock(phases: String?, block: Int, times: Int) -> String {
        let list = decode([WorkoutGuidance.Phase].self, phases) ?? []
        return encode(WorkoutGuidance.repeated(list, block: block, times: times))
    }

    /// `phases` starts a new plan (a JSON array of phases, as the editor saved it); otherwise `guidance` continues one.
    static func step(guidance: String?, phases: String?, coach: String?, seconds: Double, meters: Double,
                     distanceFresh: Bool, paused: Bool, speedMps: Double?, skip: Bool, imperial: Bool,
                     pacerMeters: Double? = nil, pacerSeconds: Double? = nil, heartRate: Int? = nil,
                     extend: Bool = false) -> Output {
        var out = guide(guidance: guidance, phases: phases, coach: coach, seconds: seconds, meters: meters,
                        distanceFresh: distanceFresh, paused: paused, speedMps: speedMps, skip: skip, imperial: imperial,
                        heartRate: heartRate, extend: extend)
        if let m = pacerMeters, let s = pacerSeconds {
            let pacer = WorkoutPacer(meters: m, seconds: s)
            if pacer.isValid {
                let ahead = pacer.aheadSeconds(distanceM: meters, activeSeconds: seconds, fresh: distanceFresh,
                                               uninterrupted: distanceFresh)
                out.pacerTitle = GuidedWorkoutText.pacerTitle
                out.pacerGoal = GuidedWorkoutText.pacerGoal(meters: m, seconds: s, imperial: imperial)
                out.pacerLine = ahead.map(GuidedWorkoutText.pacerDelta) ?? GuidedWorkoutText.pacerWaiting
                out.pacerAhead = ahead
            }
        }
        return out
    }

    static func guide(guidance: String?, phases: String?, coach: String?, seconds: Double, meters: Double,
                      distanceFresh: Bool, paused: Bool, speedMps: Double?, skip: Bool, imperial: Bool,
                      heartRate: Int? = nil, extend: Bool = false) -> Output {
        var g: WorkoutGuidance? = decode(WorkoutGuidance.self, guidance)
        var started = false
        if let list = decode([WorkoutGuidance.Phase].self, phases) {
            g = WorkoutGuidance(phases: list)
            started = true
        }
        var c = decode(WorkoutPaceCoach.self, coach) ?? WorkoutPaceCoach()
        guard var plan = g, plan.isValid else {
            return Output(guidance: nil, coach: encode(c), changed: false, announcement: nil, cue: nil, phaseTitle: nil,
                          phaseIndex: 0, phaseCount: 0, remaining: nil, remainingIsMeters: false, targetZone: nil,
                          paceText: nil, complete: false, pacerTitle: nil, pacerGoal: nil, pacerLine: nil,
                          pacerAhead: nil)
        }
        var changed = started
        if skip { changed = plan.skip(seconds: seconds, meters: meters) || changed }
        if extend { plan.extendCurrent() }
        changed = plan.update(seconds: seconds, meters: meters, distanceFresh: distanceFresh, paused: paused,
                              heartRate: heartRate) || changed
        if changed { c.reset() }
        let cue = paused ? nil : c.update(target: plan.current?.targetPace, speedMps: speedMps, seconds: seconds)
        let current = plan.current
        var out = Output(guidance: encode(plan), coach: encode(c), changed: changed,
                      announcement: changed ? (current.map { GuidedWorkoutText.announcement($0, imperial: imperial) }
                                                ?? GuidedWorkoutText.planComplete) : nil,
                      cue: cue.map(GuidedWorkoutText.cue), phaseTitle: current.map { GuidedWorkoutText.title($0.kind) },
                      phaseIndex: plan.index, phaseCount: plan.phases.count,
                      remaining: plan.remaining(seconds: seconds, meters: meters),
                      remainingIsMeters: current?.seconds == nil && current?.meters != nil,
                      targetZone: current?.targetZone,
                      paceText: current?.targetPace.map { GuidedWorkoutText.paceRange($0, imperial: imperial) },
                      complete: plan.isComplete, pacerTitle: nil, pacerGoal: nil, pacerLine: nil, pacerAhead: nil)
        out.countdown = paused ? nil : plan.countdown(seconds: seconds, meters: meters)
        out.untilBpm = current?.untilBpm
        out.untilLine = current?.untilBpm.map(IntervalText.untilPulse)
        return out
    }
}
