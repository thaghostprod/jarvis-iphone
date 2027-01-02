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
        case .professionale: return "Maschile chiara, ritmo naturale"
        case .grave: return "Maschile diversa, bassa e lenta"
        case .ultron: return "Molto grave, lenta e fredda"
        case .femminile: return "Voce italiana femminile"
        case .muta: return "Solo testo, niente voce"
        }
    }
    // Parametri nettamente distinti: anche se sul telefono c'è una sola
    // voce maschile italiana, tono/velocità/volume cambiano davvero.
    var rate: Float {
        switch self {
        case .professionale: return 0.54
        case .grave: return 0.42
        case .ultron: return 0.36
        case .femminile: return 0.55
        case .muta: return 0.5
        }
    }
    var pitch: Float {
        switch self {
        case .professionale: return 1.0
        case .grave: return 0.62
        case .ultron: return 0.45
        case .femminile: return 1.08
        case .muta: return 1.0
        }
    }
    var volume: Float {
        switch self {
        case .ultron: return 1.0
        case .grave: return 0.95
        default: return 0.9
        }
    }
}

@MainActor
final class Speaker: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    @Published private(set) var activeVoiceName = ""

    // Voci italiane sul dispositivo, migliori prima (premium > enhanced >
    // compatta). Ogni preset prende una voce diversa se disponibile.
    private func italianVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("it") }
            .sorted { qualityRank($0) > qualityRank($1) }
    }
    private func qualityRank(_ voice: AVSpeechSynthesisVoice) -> Int {
        switch voice.quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    func voice(for style: VoiceStyle) -> AVSpeechSynthesisVoice? {
        let voices = italianVoices()
        let males = voices.filter { $0.gender == .male }
        let females = voices.filter { $0.gender == .female }
        switch style {
        case .professionale:
            return males.first ?? voices.first ?? AVSpeechSynthesisVoice(language: "it-IT")
        case .grave:
            // Seconda voce maschile se esiste, altrimenti stessa voce ma
            // tono/ritmo molto diversi (dichiarato in conferma).
            return males.dropFirst().first ?? males.first ?? voices.first
        case .ultron:
            return males.dropFirst(2).first ?? males.last ?? voices.first
        case .femminile:
            return females.first ?? voices.first ?? AVSpeechSynthesisVoice(language: "it-IT")
        case .muta:
            return nil
        }
    }

    // Nome reale della voce che suonerà, per la conferma a schermo.
    func voiceDescription(for style: VoiceStyle) -> String {
        guard style != .muta else { return "Muta: solo testo" }
        guard let voice = voice(for: style) else {
            return "Voce \(style.label): nessuna voce italiana trovata, scaricala in Impostazioni > Accessibilità > Contenuto letto > Voci"
        }
        let quality: String
        switch voice.quality {
        case .premium: quality = "premium"
        case .enhanced: quality = "migliorata"
        default: quality = "base (scarica la versione migliorata in Impostazioni > Accessibilità > Contenuto letto > Voci per meno robot)"
        }
        return "Voce \(style.label) attiva: \(voice.name) \(quality)"
    }

    func speak(_ text: String, style: VoiceStyle = .professionale) {
        guard style != .muta else { stop(); return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        let chosen = voice(for: style)
        utterance.voice = chosen
        activeVoiceName = chosen?.name ?? ""
        utterance.rate = style.rate
        utterance.pitchMultiplier = style.pitch
        utterance.volume = style.volume
        utterance.preUtteranceDelay = style == .ultron ? 0.25 : 0.05
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
