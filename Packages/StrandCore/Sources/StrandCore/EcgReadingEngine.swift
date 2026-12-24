import Foundation
import WhoopProtocol
import WhoopStore

/// The lifecycle of one WHOOP MG ECG reading, shared by the Apple apps and Android. Ported from OpenStrap
/// Edge's `EcgController` (MIT, Copyright (c) 2026 OpenStrap; `lib/ecg/ecg_controller.dart`, release v0.10.0).
///
/// Pure: every event goes in with its clock, the work the host must do comes out as `Effect`s. The host owns
/// Bluetooth and the store; it reports each result back with the `run` the effect carried, so a late answer
/// from an earlier reading is dropped. Two deliberate differences from OpenStrap:
///
/// - After the verdict it keeps listening for up to `variabilityWait` seconds, because the strap may only
///   report its variability field a few seconds after the terminal packet (#891). The reading is saved
///   first, so a drop in that window loses nothing but the variability.
/// - It does not stop when the app leaves the foreground.
///
/// The result is the strap's own. NOOP is not a medical device and nothing here is a diagnosis.
public struct EcgReadingEngine: Sendable {

    public enum Phase: String, Equatable, Sendable {
        case idle, preparing, stopping
        /// Commands sent, waiting for the first packet with electrode contact.
        case waiting
        case active, contactLost, restarting
        /// Verdict received; saving, then waiting a few seconds for the variability field.
        case finishing
        case completed, unreadable, inconclusiveRetry, cancelled, failed

        public var isRunning: Bool {
            switch self {
            case .preparing, .waiting, .active, .contactLost, .restarting, .finishing, .stopping: return true
            default: return false
            }
        }
    }

    public enum Effect: Equatable, Sendable {
        /// Run `EcgControlPlan.start`, then call `started`.
        case start(Whoop5Ecg.WristSelection, run: UInt64)
        /// Run `EcgControlPlan.restart`, then call `restarted`.
        case restart(run: UInt64)
        /// Run `EcgControlPlan.cleanup`, then call `stopped`. Frames are no longer needed.
        case stop(run: UInt64)
        case save(EcgReadingRow, [EcgReadingPacketRow], run: UInt64)
        case updateVariability(id: String, value: Int, run: UInt64)
        case log(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var cleanupIncomplete = false
    public private(set) var progress = 0
    public private(set) var liveHr: Int?
    public private(set) var quality = 0
    public private(set) var interruptions = 0
    public private(set) var failureReason: String?
    public private(set) var unreadableMask: UInt8 = 0
    public private(set) var savedReadingId: String?
    /// The last eight seconds of live samples (100 Hz), oldest first. RAM only.
    public private(set) var liveSamples: [Int16] = []
    public private(set) var elapsedSeconds = 0
    /// Bumped after every stored change, so a list of saved readings knows to reload.
    public private(set) var savedRevision = 0

    public static let liveCapacity = 800
    /// OpenStrap's capture timeout. A verdict normally arrives about 40 s after contact.
    public static let captureTimeout = 120
    public static let variabilityWait = 12

    private var reducer = EcgReadingState()
    private var wrist: Whoop5Ecg.WristSelection = .left
    private var deviceId = ""
    private var windowStart: TimeInterval?
    private var startedAt: TimeInterval?
    private var finishingSince: TimeInterval?
    private var completion = EcgReadingCompletion()
    private var finalPhase: Phase = .cancelled
    private var finalReason: String?
    private var pendingVariability: Int?
    private var storedVariability: Int?
    private var timeline = Timeline()

    /// For the strap log (#891): the acknowledged start list, the first R17 frame, presence, progress, verdict.
    private struct Timeline: Sendable {
        var acknowledged: TimeInterval?
        var firstFrame: TimeInterval?
        var firstPresence: TimeInterval?
        var firstProgress: TimeInterval?
        var verdict: TimeInterval?
        var frames = 0
    }

    public init() {}

    /// Seconds left in the strap's own 30 s recording; nil while only the elapsed time is honest.
    public var remainingSeconds: Int? { EcgHeartKeyProgress(raw: UInt8(clamping: progress)).remainingSeconds }
    /// Whether incoming frames still matter.
    public var wantsFrames: Bool { phase.isRunning && phase != .stopping }

    // MARK: - Events

    public mutating func begin(wrist: Whoop5Ecg.WristSelection, retry: Bool, ready: Bool, deviceId: String,
                               identity: String, now: TimeInterval) -> [Effect] {
        guard !phase.isRunning else { return [] }
        let run = completion.begin()
        let revision = savedRevision
        let keptCompletion = completion
        self = EcgReadingEngine()
        completion = keptCompletion
        savedRevision = revision
        self.wrist = wrist
        self.deviceId = deviceId
        reducer = EcgReadingState(retriesUsed: retry ? 1 : 0)
        guard ready else {
            phase = .failed
            failureReason = "notReady"
            return []
        }
        phase = .preparing
        startedAt = now
        return [.log("start wrist=\(wrist.token) retry=\(retry) \(identity)"), .start(wrist, run: run)]
    }

    public mutating func retry(ready: Bool, identity: String, now: TimeInterval) -> [Effect] {
        guard phase == .inconclusiveRetry else { return [] }
        return begin(wrist: wrist, retry: true, ready: ready, deviceId: deviceId, identity: identity, now: now)
    }

    public mutating func started(run: UInt64, accepted: Bool, now: TimeInterval) -> [Effect] {
        guard completion.isCurrent(run), phase == .preparing else { return [] }
        guard accepted else { return finish(.failed, reason: "prepare") }
        timeline.acknowledged = now
        phase = .waiting
        return []
    }

    public mutating func restarted(run: UInt64, accepted: Bool) -> [Effect] {
        guard completion.isCurrent(run), phase == .restarting else { return [] }
        guard accepted else { return finish(.failed, reason: "restart") }
        phase = .active
        return []
    }

    public mutating func stopped(run: UInt64, confirmed: Bool) -> [Effect] {
        completion.cleanedUp(run, success: confirmed)
        publishFinished()
        return []
    }

    public mutating func cancel() -> [Effect] {
        guard phase.isRunning else { return [] }
        return phase == .finishing ? finish(.completed) : finish(.cancelled, reason: "cancelled")
    }

    public mutating func disconnected() -> [Effect] {
        guard phase.isRunning else { return [] }
        return finishKeepingSave("disconnected")
    }

    /// Back to idle after a finished reading (sheet closed).
    public mutating func reset() {
        guard !phase.isRunning else { return }
        phase = .idle
    }

    public mutating func tick(connected: Bool, now: TimeInterval) -> [Effect] {
        guard phase.isRunning, let startedAt else { return [] }
        elapsedSeconds = max(0, Int(now - startedAt))
        if !connected { return finishKeepingSave("disconnected") }
        if phase == .finishing { return finishSavedIfReady(now: now) }
        if elapsedSeconds >= Self.captureTimeout {
            return finish(.failed, reason: progress == 0 && liveSamples.isEmpty ? "noData" : "timeout")
        }
        return []
    }

    /// `now` is the monotonic clock, `wall` unix seconds.
    public mutating func frame(_ frame: [UInt8], now: TimeInterval, wall: TimeInterval) -> [Effect] {
        guard phase.isRunning, let packet = Whoop5Ecg.r17FromFrame(frame) else { return [] }
        return self.packet(packet, now: now, wall: wall)
    }

    public mutating func packet(_ packet: LabradorR17, now: TimeInterval, wall: TimeInterval) -> [Effect] {
        guard phase.isRunning else { return [] }
        noteTimeline(packet, now: now)
        guard phase != .preparing, phase != .restarting, phase != .stopping else { return [] }
        pushLive(packet.samples)
        if phase == .finishing {
            var out: [Effect] = []
            if let value = packet.variabilityRaw, pendingVariability == nil {
                pendingVariability = Int(value)
                let delay = timeline.verdict.map { String(format: "%.1f s", now - $0) } ?? "unknown"
                out.append(.log("first variability after the verdict: \(value) (raw), \(delay) after it"))
            }
            return out + finishSavedIfReady(now: now)
        }
        let wasEmpty = reducer.accepted.isEmpty
        let step = reducer.reduce(packet)
        reducer = step.state
        if wasEmpty, !reducer.accepted.isEmpty { windowStart = wall }
        if packet.progress.raw != 255 { progress = Int(packet.progress.raw) }
        liveHr = packet.liveHR > 0 ? Int(packet.liveHR) : nil
        quality = Int(packet.signalQualityRaw)
        interruptions = reducer.interruptions
        switch reducer.phase {
        case .waiting: phase = .waiting
        case .active: phase = .active
        case .contactLost: phase = .contactLost
        case .done: break
        }
        var out: [Effect] = []
        for effect in step.effects {
            switch effect {
            case .clear:
                if reducer.accepted.isEmpty { windowStart = nil }
            case .sendRestart:
                phase = .restarting
                out.append(.restart(run: completion.generation))
            case .fail(let reason):
                out += finish(.failed, reason: reason)
            case .terminal(let outcome):
                out += terminal(outcome, now: now, wall: wall)
            }
        }
        return out
    }

    /// `error` is nil when the row and its packets are stored.
    public mutating func saved(run: UInt64, id: String, error: String?, now: TimeInterval) -> [Effect] {
        guard completion.saved(run) else { return [] }
        if let error {
            savedReadingId = nil
            finalPhase = .failed
            finalReason = "save"
            if completion.finishing {
                publishFinished()
                return [.log("save failed: \(error)")]
            }
            return [.log("save failed: \(error)")] + finish(.failed, reason: "save")
        }
        savedReadingId = id
        savedRevision &+= 1
        if completion.finishing {
            publishFinished()
            return []
        }
        return finishSavedIfReady(now: now)
    }

    public mutating func variabilitySaved(run: UInt64, value: Int, ok: Bool) -> [Effect] {
        guard completion.saved(run) else { return [] }
        var out: [Effect] = []
        if ok {
            storedVariability = value
            savedRevision &+= 1
        } else {
            out.append(.log("variability update failed; original reading retained"))
        }
        if completion.finishing { publishFinished(); return out }
        return out + finish(.completed)
    }

    // MARK: - Steps

    private mutating func pushLive(_ samples: [Int16]) {
        guard !samples.isEmpty else { return }
        liveSamples.append(contentsOf: samples)
        if liveSamples.count > Self.liveCapacity { liveSamples.removeFirst(liveSamples.count - Self.liveCapacity) }
    }

    /// Every CRC-valid R17 frame counts, including the ones that arrive before the start list is acknowledged.
    private mutating func noteTimeline(_ packet: LabradorR17, now: TimeInterval) {
        timeline.frames += 1
        if timeline.firstFrame == nil { timeline.firstFrame = now }
        if timeline.firstPresence == nil, packet.presence { timeline.firstPresence = now }
        if timeline.firstProgress == nil, packet.progress.raw > 0, packet.progress.raw != 255 {
            timeline.firstProgress = now
        }
    }

    private func sinceFirstFrame(_ time: TimeInterval?) -> String {
        guard let time, let first = timeline.firstFrame else { return "none" }
        return String(format: "%+.1f s", time - first)
    }

    private mutating func terminal(_ outcome: EcgTerminalOutcome, now: TimeInterval, wall: TimeInterval) -> [Effect] {
        let t = outcome.terminal
        timeline.verdict = now
        let ack = timeline.acknowledged.map { start in
            timeline.firstFrame.map { String(format: "%+.1f s", $0 - start) } ?? "none"
        } ?? "none"
        let logs: [Effect] = [
            .log("timeline from first frame: presence \(sinceFirstFrame(timeline.firstPresence)), "
                + "progress \(sinceFirstFrame(timeline.firstProgress)), verdict \(sinceFirstFrame(now)); "
                + "first frame \(ack) after the start list was acknowledged; \(timeline.frames) frames"),
            .log("terminal frame: result=\(t.arrhythmiaCheckResultRaw) state=\(t.classifierState) "
                + "progress=\(t.progress.raw) flags=0x\(String(t.flags.raw, radix: 16)) "
                + "unreadable=0x\(String(t.unreadable.raw, radix: 16)) avgHr=\(t.averageHR) liveHr=\(t.liveHR) "
                + "quality=\(t.signalQualityRaw) variability=\(t.variabilityRaw.map(String.init) ?? "unavailable")"),
            .log("verdict kind=\(outcome.kind.rawValue) interruptions=\(reducer.interruptions) after \(elapsedSeconds) s"),
        ]
        switch outcome.kind {
        case .unreadable:
            unreadableMask = t.unreadable.raw
            return logs + finish(.unreadable)
        case .inconclusiveOfferRetry:
            return logs + finish(.inconclusiveRetry)
        case .completed, .inconclusiveFinal:
            return logs + save(outcome, now: now, wall: wall)
        }
    }

    private mutating func save(_ outcome: EcgTerminalOutcome, now: TimeInterval, wall: TimeInterval) -> [Effect] {
        let t = outcome.terminal
        let packets = reducer.accepted
        let stats = EcgWindowStats(packets)
        let start = windowStart ?? wall
        let row = EcgReadingRow(
            id: "ecg_\(Int(start * 1000))_\(t.strapSeconds)", deviceId: deviceId, wrist: wrist.token,
            startTs: Int(start), endTs: Int(wall), strapTerminalTs: Int(t.strapSeconds),
            resultCode: Int(t.arrhythmiaCheckResultRaw), category: outcome.savedCategory.rawValue,
            averageHr: t.averageHR > 0 ? Int(t.averageHR) : nil, variabilityRaw: t.variabilityRaw.map(Int.init),
            quality: Int(t.signalQualityRaw), unreadableMask: Int(t.unreadable.raw),
            interruptions: reducer.interruptions, sampleCount: stats.sampleCount,
            missingSegments: stats.missingSegments,
            status: outcome.kind == .inconclusiveFinal ? "inconclusive" : "completed")
        let rows = packets.map {
            EcgReadingPacketRow(sequence: Int($0.sequence),
                                strapSeconds: $0.isPlaceholder ? nil : Int($0.strapSeconds),
                                strapSubseconds: $0.isPlaceholder ? nil : Int($0.strapSubseconds),
                                isPlaceholder: $0.isPlaceholder, samples: $0.samples)
        }
        pendingVariability = row.variabilityRaw
        storedVariability = row.variabilityRaw
        phase = .finishing
        finishingSince = now
        completion.beginSave()
        return [.save(row, rows, run: completion.generation)]
    }

    /// The HRV update is ordered after the initial insert; it cannot silently update a nonexistent row.
    private mutating func finishSavedIfReady(now: TimeInterval) -> [Effect] {
        guard phase == .finishing, !completion.saving, let id = savedReadingId else { return [] }
        let expired = finishingSince.map { now - $0 >= Double(Self.variabilityWait) } ?? false
        guard pendingVariability != nil || expired else { return [] }
        guard let value = pendingVariability, value != storedVariability else { return finish(.completed) }
        completion.beginSave()
        return [.updateVariability(id: id, value: value, run: completion.generation)]
    }

    private mutating func finishKeepingSave(_ reason: String) -> [Effect] {
        let kept = savedReadingId != nil || completion.saving
        return finish(kept ? .completed : .failed, reason: kept ? nil : reason)
    }

    /// Publishes the outcome only after both persistence and cleanup settle.
    private mutating func finish(_ final: Phase, reason: String? = nil) -> [Effect] {
        guard completion.requestFinish() else { return [] }
        finalPhase = final
        finalReason = reason
        phase = .stopping
        return [.stop(run: completion.generation)]
    }

    private mutating func publishFinished() {
        guard completion.canPublish else { return }
        cleanupIncomplete = completion.cleanupSucceeded != true
        failureReason = finalReason
        phase = finalPhase
    }
}
