import Foundation
import StrandCore
import WhoopProtocol
import WhoopStore

/// The Apple host of one WHOOP MG ECG reading. `EcgReadingEngine` in the shared core decides everything; this
/// sends its commands through `BLEManager`, stores its rows and republishes its state for the screens.
@MainActor
final class EcgReadingController: ObservableObject {
    typealias Phase = EcgReadingEngine.Phase

    @Published private var engine = EcgReadingEngine()

    var phase: Phase { engine.phase }
    var cleanupIncomplete: Bool { engine.cleanupIncomplete }
    var progress: Int { engine.progress }
    var remainingSeconds: Int? { engine.remainingSeconds }
    var liveHr: Int? { engine.liveHr }
    var quality: Int { engine.quality }
    var interruptions: Int { engine.interruptions }
    var failureReason: String? { engine.failureReason }
    var unreadableMask: UInt8 { engine.unreadableMask }
    var savedReadingId: String? { engine.savedReadingId }
    var liveSamples: [Int16] { engine.liveSamples }
    var elapsedSeconds: Int { engine.elapsedSeconds }
    var savedRevision: Int { engine.savedRevision }

    private let ble: BLEManager
    private let repo: Repository
    private let clock: () -> TimeInterval
    private var timer: Timer?

    init(ble: BLEManager, repo: Repository, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.ble = ble
        self.repo = repo
        self.clock = clock
    }

    var isReady: Bool { ble.ecgReadingReady }

    /// Start a reading on `wrist`.
    func begin(wrist: Whoop5Ecg.WristSelection) {
        perform(engine.begin(wrist: wrist, retry: false, ready: ble.ecgReadingReady, deviceId: ble.ecgReadingDeviceId,
                             identity: ble.ecgReadingStrapIdentity, now: clock()))
    }

    /// Spends the single inconclusive retry.
    func retry() {
        perform(engine.retry(ready: ble.ecgReadingReady, identity: ble.ecgReadingStrapIdentity, now: clock()))
    }

    func cancel() { perform(engine.cancel()) }

    /// Back to idle after a finished reading (sheet closed).
    func reset() { engine.reset() }

    private func perform(_ effects: [EcgReadingEngine.Effect]) {
        for effect in effects {
            switch effect {
            case .log(let line):
                ble.ecgReadingLog(line)
            case .start(let wrist, let run):
                listen()
                Task { [weak self] in
                    guard let self else { return }
                    let ok = await self.ble.ecgReadingStart(wrist: wrist)
                    self.perform(self.engine.started(run: run, accepted: ok, now: self.clock()))
                }
            case .restart(let run):
                Task { [weak self] in
                    guard let self else { return }
                    let ok = await self.ble.ecgReadingRestart()
                    self.perform(self.engine.restarted(run: run, accepted: ok))
                }
            case .stop(let run):
                stopListening()
                Task { [weak self] in
                    guard let self else { return }
                    let ok = await self.ble.ecgReadingStop()
                    self.perform(self.engine.stopped(run: run, confirmed: ok))
                }
            case .save(let row, let packets, let run):
                Task { [weak self] in
                    guard let self else { return }
                    var failure: String?
                    do {
                        guard let store = await self.repo.storeHandle() else { throw CocoaError(.fileNoSuchFile) }
                        try await store.saveEcgReading(row, packets: packets)
                    } catch { failure = error.localizedDescription }
                    self.perform(self.engine.saved(run: run, id: row.id, error: failure, now: self.clock()))
                }
            case .updateVariability(let id, let value, let run):
                Task { [weak self] in
                    guard let self else { return }
                    var ok = false
                    if let store = await self.repo.storeHandle() {
                        ok = (try? await store.updateEcgReadingVariability(id: id, variabilityRaw: value)) != nil
                    }
                    self.perform(self.engine.variabilitySaved(run: run, value: value, ok: ok))
                }
            }
        }
    }

    private func listen() {
        ble.ecgReadingFrameSink = { [weak self] frame in
            // Only an R17 packet changes the reading; every other notification would republish for nothing.
            guard let self, let packet = Whoop5Ecg.r17FromFrame(frame) else { return }
            self.perform(self.engine.packet(packet, now: self.clock(), wall: Date().timeIntervalSince1970))
        }
        ble.ecgReadingDisconnectSink = { [weak self] in
            guard let self else { return }
            self.perform(self.engine.disconnected())
        }
        ble.ecgReadingCancelSink = { [weak self] in self?.cancel() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.perform(self.engine.tick(connected: self.ble.state.connected, now: self.clock()))
            }
        }
    }

    private func stopListening() {
        timer?.invalidate()
        timer = nil
        ble.ecgReadingFrameSink = nil
        ble.ecgReadingDisconnectSink = nil
        ble.ecgReadingCancelSink = nil
    }
}
