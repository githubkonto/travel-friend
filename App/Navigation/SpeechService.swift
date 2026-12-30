import AVFoundation

/// One Swedish voice for both turns and suggestions, so they never talk over each other.
@MainActor
final class SpeechService: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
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
    private let signal = try? AVAudioPlayer(data: SignalSound.wav)

    override init() {
        super.init()
        synthesizer.delegate = self
        signal?.delegate = self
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

    /// A short sound that calls for attention. Heard at once, also during a turn instruction and with the voice off.
    func signal(then text: String?) {
        activate()
        signal?.currentTime = 0
        let plays = signal?.play() ?? false
        TripLog.write("signal", ["plays": plays, "out": AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue)])
        if let text { speak(text, "warning", after: plays ? SignalSound.duration : 0) }
    }

    func silence() {
        waiting = []
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String, _ kind: String, interrupted: Bool = false, after delay: TimeInterval = 0) {
        guard isReady else { return waiting.append((text, kind)) }
        activate()
        TripLog.write("said", ["kind": kind, "text": text, "interrupted": interrupted,
                               "out": AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue)])
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.preUtteranceDelay = delay
        synthesizer.speak(utterance)
    }

    private func activate() {
        do { try AVAudioSession.sharedInstance().setActive(true) } catch { TripLog.write("audioFailed", ["error": TripLog.code(error)]) }
    }

    /// Lets music return to full volume, once nothing more is to be heard.
    private func finish() {
        guard !synthesizer.isSpeaking, signal?.isPlaying != true else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in finish() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in finish() }
    }
}
