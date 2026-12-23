import AVFoundation

/// One Swedish voice for both turns and suggestions, so they never talk over each other.
@MainActor
final class SpeechService: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private lazy var voice: AVSpeechSynthesisVoice? = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == "sv-SE" }
        .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "sv-SE")

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }

    /// Turn instructions always win.
    func sayTurn(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        speak(text)
    }

    /// Dropped when something is already being said.
    func saySuggestion(_ text: String) {
        if !synthesizer.isSpeaking { speak(text) }
    }

    /// Said after anything already being said, but a turn still interrupts it.
    func sayWarning(_ text: String) { speak(text) }

    func silence() { synthesizer.stopSpeaking(at: .immediate) }

    private func speak(_ text: String) {
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard !synthesizer.isSpeaking else { return }  // more is waiting to be said
        // Lets music return to full volume.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
