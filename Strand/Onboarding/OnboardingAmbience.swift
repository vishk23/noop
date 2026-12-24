import Foundation
import AVFoundation

/// A calm sound bed for the onboarding (owner 2026-11-08, concept rounds 1 and 7): a soft chord made on the device,
/// as the breathing tones are, so there is no file, no licence and nothing to download. It breathes slowly and
/// moves with the day the pictures tell, from a light morning chord to a warm evening one, and ends on a warm chord.
///
/// On from the start (owner 2026-11-28: "standardmäßig aktiviert, man kann ihn ausschalten"); switching it off is
/// remembered (`enabledKey`). It plays as ambient audio, so the silent switch mutes it, and it stays quiet while
/// other audio is already playing.
///
/// Analysis migration required: no. Sound only.
@MainActor
final class OnboardingAmbience: ObservableObject {
    static let shared = OnboardingAmbience()
    static let enabledKey = "onboarding.sound"

    @Published private(set) var enabled = UserDefaults.standard.object(forKey: OnboardingAmbience.enabledKey) as? Bool ?? true

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let voices = Voices()
    private var running = false

    /// The chord for each part of the day, in hertz: morning light, then warmer and lower towards the evening.
    private static let chords: [[Double]] = [
        [220.00, 329.63, 440.00, 554.37],   // A major, open and light
        [196.00, 293.66, 392.00, 493.88],   // G major
        [174.61, 261.63, 349.23, 440.00],   // F major
        [164.81, 246.94, 329.63, 415.30],   // E major
        [146.83, 220.00, 293.66, 369.99],   // D major, warm
        [130.81, 196.00, 261.63, 329.63],   // C major, the evening's rest
    ]

    func toggle() { setEnabled(!enabled) }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on { start() } else { stop(fade: 1.2) }
    }

    /// Starts the sound if the wearer wants it (the step views call this on appear).
    func resumeIfWanted() { if enabled { start() } }

    /// Moves the chord to the part of the day `progress` (0 to 1) stands for.
    func follow(progress: Double) {
        let index = min(Self.chords.count - 1, max(0, Int((progress * Double(Self.chords.count - 1)).rounded())))
        voices.setTargets(Self.chords[index])
    }

    /// Quiet while the onboarding is not on screen (the app went to the background); `resumeIfWanted` brings it back.
    func pause() { stop(fade: 0.6) }

    /// The end: the warm evening chord, then a slow fade.
    func finish() {
        guard running else { return }
        voices.setTargets(Self.chords[Self.chords.count - 1])
        stop(fade: 4)
    }

    private func start() {
        guard !running else { voices.fade(to: 1, seconds: 3); return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Someone already listening to music keeps their music; the onboarding stays quiet.
        guard !session.secondaryAudioShouldBeSilencedHint else { return }
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true, options: [])
        #endif
        let format = engine.outputNode.inputFormat(forBus: 0)
        let rate = format.sampleRate > 0 ? format.sampleRate : 44_100
        let voices = self.voices
        voices.sampleRate = rate
        let node = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = voices.next()
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = sample
                }
            }
            return noErr
        }
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: mono)
        engine.mainMixerNode.outputVolume = 1
        do {
            try engine.start()
            source = node
            running = true
            voices.fade(to: 1, seconds: 3)
        } catch {
            engine.detach(node)
        }
    }

    private func stop(fade seconds: Double) {
        guard running else { return }
        voices.fade(to: 0, seconds: seconds)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds + 0.2))
            // Switched on again while it faded: it keeps playing.
            guard self.voices.isSilent else { return }
            self.tearDown()
        }
    }

    private func tearDown() {
        guard running else { return }
        engine.stop()
        if let source { engine.detach(source) }
        source = nil
        running = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }
}

/// The four voices, read on the audio thread. Each glides to its target, and the whole bed swells slowly, so the
/// sound breathes rather than hums.
///
/// The main thread only writes single Doubles into storage allocated once (`targets`, the level fields), never
/// replaces a Swift array the render thread reads: swapping an array under a reader can free the buffer it is
/// reading. A frame that reads one voice's old target and another's new one is inaudible. `frequencies` and
/// `phases` are touched by the render thread alone.
private final class Voices: @unchecked Sendable {
    var sampleRate: Double = 44_100
    private var frequencies: [Double] = [220.00, 329.63, 440.00, 554.37]
    private let targets: UnsafeMutablePointer<Double> = {
        let p = UnsafeMutablePointer<Double>.allocate(capacity: 4)
        p.initialize(from: [220.00, 329.63, 440.00, 554.37], count: 4)
        return p
    }()
    private var phases: [Double] = [0, 0, 0, 0]
    private var swell: Double = 0
    private var level: Double = 0
    private var levelTarget: Double = 0
    private var levelStep: Double = 0
    /// Quiet on purpose: a bed under the words, not music.
    private let gain: Double = 0.05

    var isSilent: Bool { level <= 0.0001 && levelTarget == 0 }

    deinit { targets.deallocate() }

    func setTargets(_ list: [Double]) {
        guard list.count == 4 else { return }
        for i in 0..<4 { targets[i] = list[i] }
    }

    func fade(to target: Double, seconds: Double) {
        levelTarget = target
        levelStep = abs(target - level) / max(1, seconds * sampleRate)
    }

    func next() -> Float {
        if level < levelTarget { level = min(levelTarget, level + levelStep) }
        else if level > levelTarget { level = max(levelTarget, level - levelStep) }
        swell += 2 * .pi * 0.08 / sampleRate            // one slow breath about every twelve seconds
        if swell > 2 * .pi { swell -= 2 * .pi }
        var sum = 0.0
        for i in 0..<frequencies.count {
            frequencies[i] += (targets[i] - frequencies[i]) * 0.00002   // a glide of a few seconds
            phases[i] += 2 * .pi * frequencies[i] / sampleRate
            if phases[i] > 2 * .pi { phases[i] -= 2 * .pi }
            // Upper voices quieter, each breathing a little out of step with the others.
            let weight = 1.0 / Double(i + 1)
            let breath = 0.65 + 0.35 * sin(swell + Double(i) * 1.3)
            sum += sin(phases[i]) * weight * breath
        }
        return Float(sum * gain * level)
    }
}
