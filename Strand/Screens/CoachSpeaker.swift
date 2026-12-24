import Foundation
import AVFoundation

/// Reads a coach reply aloud with the device's own voices. Nothing leaves the device: speech synthesis
/// runs locally, the same engine the workout voice uses.
@MainActor
final class CoachSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = CoachSpeaker()

    /// The message being read, nil when silent.
    @Published private(set) var speakingID: UUID?

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Read `text`, or stop when this message is already being read.
    func toggle(_ id: UUID, text: String) {
        if speakingID == id { stop(); return }
        speak(id, text: text)
    }

    func speak(_ id: UUID, text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: Self.plain(text))
        utterance.voice = Self.voice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speakingID = nil
    }

    /// The chosen voice, or the best installed voice for the coach's language.
    static func voice() -> AVSpeechSynthesisVoice? {
        if let id = CoachChatPrefs.voiceIdentifier, let chosen = AVSpeechSynthesisVoice(identifier: id) {
            return chosen
        }
        let language = CoachReplyLanguage.current.identifier
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language.prefix(2)) }
        return candidates.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: language)
    }

    /// The installed voices for the coach's language, best first, for the settings picker.
    static func voicesForCoachLanguage() -> [AVSpeechSynthesisVoice] {
        let language = String(CoachReplyLanguage.current.identifier.prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    /// Markdown reduced to what a voice should say: no symbols, no link targets, tables read as lines.
    nonisolated static func plain(_ markdown: String) -> String {
        var text = markdown
        // Links keep their words.
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        // Emphasis, headings, code and list markers.
        for pattern in [#"[*_`#>]+"#, #"(?m)^\s*[-+]\s+"#, #"(?m)^\s*\d+\.\s+"#, #"\|"#, #"(?m)^[-: ]{3,}$"#] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !self.synthesizer.isSpeaking { self.speakingID = nil }
        }
    }
}
