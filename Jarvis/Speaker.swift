import Combine
import AVFoundation

enum VoiceStyle: String, CaseIterable, Identifiable {
    case professionale
    case grave
    case ultron
    case femminile
    case muta

    var id: String { rawValue }
    var label: String {
        switch self {
        case .professionale: return "Professionale"
        case .grave: return "Grave"
        case .ultron: return "Ultron"
        case .femminile: return "Femminile"
        case .muta: return "Muta"
        }
    }
    var detail: String {
        switch self {
        case .professionale: return "Maschile chiara, la tua scelta"
        case .grave: return "Maschile più bassa e lenta"
        case .ultron: return "Molto grave e fredda"
        case .femminile: return "Voce italiana femminile"
        case .muta: return "Solo testo, niente voce"
        }
    }
}

@MainActor
final class Speaker: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, style: VoiceStyle = .professionale) {
        guard style != .muta else { stop(); return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let italian = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "it-IT" }
        switch style {
        case .professionale:
            utterance.voice = italian.first { $0.gender == .male } ?? AVSpeechSynthesisVoice(language: "it-IT")
            utterance.rate = 0.52
            utterance.pitchMultiplier = 0.92
        case .grave:
            utterance.voice = italian.first { $0.gender == .male } ?? AVSpeechSynthesisVoice(language: "it-IT")
            utterance.rate = 0.47
            utterance.pitchMultiplier = 0.72
        case .ultron:
            utterance.voice = italian.first { $0.gender == .male } ?? AVSpeechSynthesisVoice(language: "it-IT")
            utterance.rate = 0.45
            utterance.pitchMultiplier = 0.58
        case .femminile:
            utterance.voice = italian.first { $0.gender == .female } ?? AVSpeechSynthesisVoice(language: "it-IT")
            utterance.rate = 0.52
            utterance.pitchMultiplier = 1.0
        case .muta:
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
