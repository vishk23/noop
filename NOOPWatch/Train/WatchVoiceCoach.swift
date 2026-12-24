import AVFoundation
import Foundation
import WatchKit

/// Short spoken cues during a workout, through Apple's own speech (`AVSpeechSynthesizer`), only while
/// headphones are connected: the end of a rest with the next set, the last seconds of a rest, a split, a
/// new heart-rate zone. Music ducks under the voice and comes back after it. Nothing is said through the
/// watch speaker, where a voice in a gym or on a street is unwanted. On by default; the wearer turns it off
/// in the strength controls or a sport's alerts.
final class WatchVoiceCoach: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = WatchVoiceCoach()
    static let enabledKey = "noop.watch.voiceCues"

    private let synthesizer = AVSpeechSynthesizer()

    override private init() {
        super.init()
        synthesizer.delegate = self
    }

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    /// Bluetooth or wired headphones are the audio route.
    var headphonesConnected: Bool {
        let headphones: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { headphones.contains($0.portType) }
    }

    /// Speaks `text` when cues are on and headphones connected; a newer cue cuts an older one short.
    func say(_ text: String) {
        guard isEnabled, headphonesConnected, !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        try? session.setActive(true)
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first)
        synthesizer.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // Hands the sound back to the music at full volume.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Phrases

    /// "Rest over. Next: Barbell Bench Press, 80 kilograms, 6 reps."
    static func restOver(next title: String?, set: (weight: Double?, reps: Int?)?, pounds: Bool) -> String {
        guard let title else { return String(localized: "Rest over. Workout complete.") }
        var parts = [title]
        if let weight = set?.weight, weight > 0 {
            let value = weight.formatted(.number.precision(.fractionLength(0...2)))
            parts.append(pounds ? String(localized: "\(value) pounds") : String(localized: "\(value) kilograms"))
        }
        if let reps = set?.reps { parts.append(String(localized: "\(reps) reps")) }
        return String(localized: "Rest over. Next: \(parts.joined(separator: ", ")).")
    }

    /// "Kilometre 3: 5 minutes, 12 seconds."
    static func split(index: Int, duration: TimeInterval, miles: Bool) -> String {
        let time = Duration.seconds(duration.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return miles ? String(localized: "Mile \(index): \(time).") : String(localized: "Kilometre \(index): \(time).")
    }

    static func zone(_ zone: Int) -> String { String(localized: "Zone \(zone).") }
}
