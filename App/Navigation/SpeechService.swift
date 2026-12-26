import AVFoundation

/// One Swedish voice for both turns and suggestions, so they never talk over each other.
@MainActor
final class SpeechService: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    /// The best Swedish voice. Listing the voices can take seconds after the phone has started, so it never happens on the main thread.
    private static let voice = Task.detached(priority: .userInitiated) {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "sv-SE" }
            .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "sv-SE")
    }
    private var voice: AVSpeechSynthesisVoice?
    private var isReady = false
    /// Said as soon as the voice has been found.
    private var waiting: [(text: String, kind: String)] = []

    override init() {
        super.init()
        synthesizer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        Task { [weak self] in
            let voice = await Self.voice.value
            guard let self else { return }
            self.voice = voice
            isReady = true
            let texts = waiting
            waiting = []
            for (text, kind) in texts { speak(text, kind) }
        }
    }

    /// Turn instructions always win.
    func sayTurn(_ text: String) {
        waiting = []
        let interrupted = synthesizer.stopSpeaking(at: .immediate)
        speak(text, "turn", interrupted: interrupted)
    }

    /// Dropped when something is already being said.
    func saySuggestion(_ text: String) {
        if !synthesizer.isSpeaking, waiting.isEmpty { speak(text, "suggestion") }
    }

    /// Said after anything already being said, but a turn still interrupts it.
    func sayWarning(_ text: String) { speak(text, "warning") }

    func silence() {
        waiting = []
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String, _ kind: String, interrupted: Bool = false) {
        guard isReady else { return waiting.append((text, kind)) }
        do { try AVAudioSession.sharedInstance().setActive(true) } catch { TripLog.write("audioFailed", ["error": TripLog.code(error)]) }
        TripLog.write("said", ["kind": kind, "text": text, "interrupted": interrupted,
                               "out": AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue)])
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
