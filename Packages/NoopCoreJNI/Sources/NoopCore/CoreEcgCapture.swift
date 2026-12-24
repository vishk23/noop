import Foundation
import StrandCore
import WhoopProtocol
import WhoopStore

/// One ECG reading on Android: `EcgReadingEngine` with the acknowledged command lists around it and the save into
/// the store. Kotlin owns the Bluetooth write; every answer carries the next command to send, and Kotlin reports
/// the sequence it went out with before it forwards another frame. Calls come from one Kotlin thread, in order.
actor CoreEcgCapture {
    static let shared = CoreEcgCapture()

    private enum Running { case precleanup(Whoop5Ecg.WristSelection, run: UInt64), start(run: UInt64), restart(run: UInt64), stop(run: UInt64) }

    private var engine = EcgReadingEngine()
    private var runner = EcgCommandRunner()
    private var running: Running?
    private var token = 0
    private var mayBeRunning = false
    private var linkLost = false
    private var logs: [String] = []

    struct Send: Encodable {
        var token: Int, opcode: Int, payload: [Int], cleanup: Bool
    }
    struct Snapshot: Encodable {
        var phase: String, running: Bool, title: String, hint: String
        var progress: Int, remaining: Int?, elapsed: Int, liveHr: Int?, quality: Int, interruptions: Int
        /// Why a failed or cancelled reading ended, or what was wrong with an unreadable one.
        var failure: String?, unreadable: [String]
        var savedReadingId: String?, savedRevision: Int, cleanupIncomplete: Bool, mayBeRunning: Bool
        /// The trace as it is drawn, only in answers that can have changed it.
        var live: [Int]?
        var send: Send?
        var logs: [String]
    }

    func handle(_ args: [String: Any], store: WhoopStore) async -> String {
        let now = (args["now"] as? NSNumber)?.doubleValue ?? 0
        let wall = (args["wall"] as? NSNumber)?.doubleValue ?? 0
        let ready = args["ready"] as? Bool ?? false
        let identity = args["identity"] as? String ?? ""
        var withLive = false
        switch args["event"] as? String {
        case "begin":
            begin(args)
            let wrist: Whoop5Ecg.WristSelection = args["wrist"] as? String == "right" ? .right : .left
            withLive = true
            await perform(engine.begin(wrist: wrist, retry: false, ready: ready, deviceId: args["deviceId"] as? String ?? "",
                                       identity: identity, now: now), now: now, store: store)
        case "retry":
            begin(args)
            withLive = true
            await perform(engine.retry(ready: ready, identity: identity, now: now), now: now, store: store)
        case "sent":
            guard (args["token"] as? NSNumber)?.intValue == token else { break }
            let sequence = (args["sequence"] as? NSNumber)?.intValue ?? -1
            if sequence < 0 { logs.append("a command was not sent (link or gate refused it)") }
            await settle(runner.sent(sequence: sequence < 0 ? nil : UInt8(truncatingIfNeeded: sequence), now: now), now: now, store: store)
        case "frame":
            guard let data = (args["frame"] as? String).flatMap({ Data(base64Encoded: $0) }) else { break }
            let frame = [UInt8](data)
            await settle(runner.frame(frame, now: now), now: now, store: store)
            withLive = engine.wantsFrames
            await perform(engine.frame(frame, now: now, wall: wall), now: now, store: store)
        case "tick":
            await settle(runner.tick(now: now), now: now, store: store)
            await perform(engine.tick(connected: args["connected"] as? Bool ?? false, now: now), now: now, store: store)
        case "cancel":
            await perform(engine.cancel(), now: now, store: store)
        case "disconnected":
            linkLost = true
            // The engine hears of the drop first, so it names the drop and not the command the drop cut short.
            let effects = engine.disconnected()
            if effects.isEmpty { await settle(runner.abort(), now: now, store: store) }
            await perform(effects, now: now, store: store)
        case "reset":
            engine.reset()
        default:
            break
        }
        return answer(withLive: withLive)
    }

    private func begin(_ args: [String: Any]) {
        guard !engine.phase.isRunning else { return }
        mayBeRunning = args["mayBeRunning"] as? Bool ?? false
        linkLost = false
        runner = EcgCommandRunner()
        running = nil
    }

    private func perform(_ effects: [EcgReadingEngine.Effect], now: TimeInterval, store: WhoopStore) async {
        for effect in effects {
            switch effect {
            case .log(let line):
                logs.append(line)
            case .start(let wrist, let run):
                if mayBeRunning {
                    launch(.precleanup(wrist, run: run), EcgControlPlan.cleanup, cleanup: true)
                } else {
                    start(wrist, run: run)
                }
            case .restart(let run):
                launch(.restart(run: run), EcgControlPlan.restart, cleanup: false)
            case .stop(let run):
                if linkLost {
                    runner = EcgCommandRunner()
                    running = nil
                    await perform(engine.stopped(run: run, confirmed: false), now: now, store: store)
                } else {
                    launch(.stop(run: run), EcgControlPlan.cleanup, cleanup: true)
                }
            case .save(let row, let packets, let run):
                var failure: String?
                do { try await store.saveEcgReading(row, packets: packets) } catch { failure = "\(error)" }
                await perform(engine.saved(run: run, id: row.id, error: failure, now: now), now: now, store: store)
            case .updateVariability(let id, let value, let run):
                let ok = (try? await store.updateEcgReadingVariability(id: id, variabilityRaw: value)) != nil
                await perform(engine.variabilitySaved(run: run, value: value, ok: ok), now: now, store: store)
            }
        }
    }

    private func start(_ wrist: Whoop5Ecg.WristSelection, run: UInt64) {
        mayBeRunning = true
        launch(.start(run: run), EcgControlPlan.start(wrist: wrist), cleanup: false)
    }

    private func launch(_ what: Running, _ commands: [EcgControlPlan.Command], cleanup: Bool) {
        running = what
        runner.run(commands, cleanup: cleanup)
    }

    /// A finished command list hands its verdict to the engine.
    private func settle(_ verdict: Bool?, now: TimeInterval, store: WhoopStore) async {
        guard let verdict, let what = running else { return }
        running = nil
        switch what {
        case .precleanup(let wrist, let run):
            if verdict { start(wrist, run: run) } else {
                await perform(engine.started(run: run, accepted: false, now: now), now: now, store: store)
            }
        case .start(let run):
            await perform(engine.started(run: run, accepted: verdict, now: now), now: now, store: store)
        case .restart(let run):
            await perform(engine.restarted(run: run, accepted: verdict), now: now, store: store)
        case .stop(let run):
            if verdict { mayBeRunning = false }
            await perform(engine.stopped(run: run, confirmed: verdict), now: now, store: store)
        }
    }

    private func answer(withLive: Bool) -> String {
        var send: Send?
        if let step = runner.next() {
            token += 1
            send = Send(token: token, opcode: Int(step.command.opcode), payload: step.command.payload.map(Int.init), cleanup: step.cleanup)
        }
        defer { logs = [] }
        let live = withLive
            ? EcgReadingStrip.centered(engine.liveSamples.map(Optional.some)).map { Int(($0 ?? 0).rounded()) } : nil
        return CoreRead.json(Snapshot(
            phase: engine.phase.rawValue, running: engine.phase.isRunning, title: Self.title(engine.phase),
            hint: Self.hint(engine.phase), progress: engine.progress, remaining: engine.remainingSeconds,
            elapsed: engine.elapsedSeconds, liveHr: engine.liveHr, quality: engine.quality,
            interruptions: engine.interruptions,
            failure: engine.phase == .failed || engine.phase == .cancelled ? Self.failure(engine.failureReason) : nil,
            unreadable: engine.phase == .unreadable ? CoreEcg.unreadable(engine.unreadableMask) : [],
            savedReadingId: engine.savedReadingId, savedRevision: engine.savedRevision,
            cleanupIncomplete: engine.cleanupIncomplete, mayBeRunning: mayBeRunning, live: live, send: send, logs: logs))
    }

    /// `EcgReadingSheet.statusTitle`.
    static func title(_ phase: EcgReadingEngine.Phase) -> String {
        switch phase {
        case .preparing: return String(localized: "Preparing the strap")
        case .stopping: return String(localized: "Stopping")
        case .waiting: return String(localized: "Touch the clasp")
        case .contactLost: return String(localized: "Contact lost")
        case .restarting: return String(localized: "Restarting")
        case .finishing: return String(localized: "Result received")
        default: return String(localized: "Recording")
        }
    }

    /// `EcgReadingSheet.statusHint`.
    static func hint(_ phase: EcgReadingEngine.Phase) -> String {
        switch phase {
        case .preparing: return String(localized: "Waiting for the strap to confirm each command.")
        case .stopping: return String(localized: "Switching the strap's ECG off.")
        case .waiting: return String(localized: "Hold both indents with the fingers of your other hand.")
        case .contactLost: return String(localized: "Hold the clasp again; the reading continues.")
        case .restarting: return String(localized: "Keep holding the clasp.")
        case .finishing: return String(localized: "Saving the reading.")
        default: return String(localized: "Keep still and keep holding the clasp.")
        }
    }

    /// `EcgCategoryText.failure`.
    static func failure(_ reason: String?) -> String {
        switch reason {
        case "notReady": return String(localized: "Connect your WHOOP MG and switch on the ECG experiment first.")
        case "prepare": return String(localized: "The strap did not confirm the start commands.")
        case "restart": return String(localized: "The strap did not confirm the restart.")
        case "disconnected": return String(localized: "The strap disconnected during the reading.")
        case "noData": return String(localized: "The strap sent no ECG data.")
        case "timeout": return String(localized: "The strap did not finish within two minutes.")
        case "interruptions": return String(localized: "Contact with the clasp was lost three times.")
        case "progress_255": return String(localized: "The strap stopped the reading.")
        case "save": return String(localized: "The reading could not be saved.")
        case "cancelled": return String(localized: "Reading cancelled.")
        default: return String(localized: "The reading did not finish.")
        }
    }
}
