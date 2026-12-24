import Combine
import AVFoundation

@MainActor
final class Speaker: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    func speak(_ text: String, ultron: Bool = false) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let italian = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "it-IT" }
        utterance.voice = ultron
            ? (italian.first { $0.gender == .male } ?? AVSpeechSynthesisVoice(language: "it-IT"))
            : AVSpeechSynthesisVoice(language: "it-IT")
        utterance.rate = ultron ? 0.47 : 0.52
        utterance.pitchMultiplier = ultron ? 0.62 : 0.92
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }
    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
