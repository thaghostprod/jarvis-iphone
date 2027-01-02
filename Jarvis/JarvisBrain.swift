import Combine
import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLMCommon
import MLXLLM
import Tokenizers

enum BrainModel: String, CaseIterable, Identifiable {
    case uncensored4B
    case qwen4B
    case qwen17B

    var id: String { rawValue }
    var label: String {
        switch self {
        case .uncensored4B: return "Uncensored 4B"
        case .qwen4B: return "Qwen3 4B"
        case .qwen17B: return "Qwen3 1.7B veloce"
        }
    }
    var detail: String {
        switch self {
        case .uncensored4B: return "Più libero, circa 2,3 GB"
        case .qwen4B: return "Standard, circa 2,3 GB"
        case .qwen17B: return "Più leggero e veloce, circa 1 GB"
        }
    }
    var modelID: String {
        switch self {
        case .uncensored4B: return "mlx-community/Josiefied-Qwen3-4B-Instruct-2507-abliterated-v1-4bit"
        case .qwen4B: return "mlx-community/Qwen3-4B-4bit"
        case .qwen17B: return "mlx-community/Qwen3-1.7B-4bit"
        }
    }
}

enum PromptKind {
    case factual, normal, creative, complex
    var temperature: Float {
        switch self {
        case .factual: return 0.2
        case .normal: return 0.6
        case .creative: return 0.9
        case .complex: return 0.35
        }
    }
    var maxTokens: Int {
        switch self {
        case .complex: return 640
        case .factual, .normal, .creative: return 320
        }
    }
    var thinking: Bool {
        switch self {
        case .complex: return true
        case .factual, .normal, .creative: return false
        }
    }
}

@MainActor
final class JarvisBrain: ObservableObject {
    enum State: Equatable {
        case idle, loading, ready, thinking
        case failed(String)
    }
    @Published private(set) var state: State = .idle
    @Published private(set) var model: BrainModel = .uncensored4B
    @Published private(set) var customModelID: String? = UserDefaults.standard.string(forKey: "customBrainModelID")
    private var container: MLXLMCommon.ModelContainer?
    private var isResponding = false
    private var isPreparing = false

    func prepare(model selected: BrainModel = .uncensored4B) async {
        // Se un caricamento è già in corso, aspettalo invece di tornare
        // subito con il cervello non pronto (blocco silenzioso).
        while isPreparing {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        if container != nil && model == selected && customModelID == nil { return }
        isPreparing = true
        defer { isPreparing = false }
        model = selected
        container = nil
        state = .loading
        do {
            let loaded = try await #huggingFaceLoadModelContainer(
                configuration: ModelConfiguration(id: customModelID ?? selected.modelID)
            )
            container = loaded
            state = .ready
        } catch {
            state = .failed("Modello locale non caricato: \(error.localizedDescription)")
        }
    }

    private func makeSession(_ container: MLXLMCommon.ModelContainer, kind: PromptKind) -> ChatSession {
        ChatSession(
            container,
            instructions: Self.instructions,
            generateParameters: GenerateParameters(maxTokens: kind.maxTokens, maxKVSize: 2048, temperature: kind.temperature)
        )
    }

    static let instructions: String = [
        "Sei Jarvis, assistente personale locale di alev, sul suo iPhone. Regole fisse:",
        "- Rispondi solo in italiano, breve, diretto, concreto. Niente preamboli inutili.",
        "- Usa riassunto, conversazione recente e memoria se pertinenti; non ripeterli senza motivo.",
        "- Distingui fatti, ipotesi e cose che non sai. Se manca un dato, dillo in una riga e fai una sola domanda breve.",
        "- Non inventare azioni eseguite, numeri, date o dati del telefono: quelli li danno gli strumenti locali.",
        "- Problemi complessi: piano in passi numerati, un passo per riga.",
        "- Idee video per ofc_alev_: hook nei primi 2 secondi con domanda, storia completa 25-35 secondi, escalation assurda, finale con domanda binaria per i commenti, caption pronta. Personaggi enormi, dialoghi divertenti, niente scene casuali e niente scene loop/ripetute.",
        "Esempi di stile:",
        "alev: jarvis è stupido? -> Il cervello locale è piccolo: capisce frasi semplici, ma ragionamento lungo e memoria sono limitati. Per il salto vero serve un modello più grande sulla Ally.",
        "alev: dammi un'idea video -> Hook: Hai mangiato? detto da una mamma cubo enorme in primo piano. Escalation: ogni risposta fa crescere il piatto. Finale: il piatto diventa la mamma. Caption: MENTE o DICE LA VERITÀ?",
        "alev: quanto manca a 500 follower? -> Non ho il numero aggiornato in locale: dimmelo tu o controlliamo Instagram, poi calcolo io la differenza esatta."
    ].joined(separator: "\n")

    func unloadForImageGeneration() {
        guard !isResponding else { return }
        container = nil
        state = .idle
    }

    var isReady: Bool { container != nil }

    // Dopo la generazione immagine il cervello testo si ricarica da solo.
    // Ritorna nil se pronto, altrimenti l'errore chiaro da mostrare.
    func reloadAfterImageGeneration() async -> String? {
        if container != nil { state = .ready; return nil }
        await prepare(model: model)
        if container != nil { return nil }
        if case .failed(let message) = state {
            return "Cervello testo non ricaricato dopo l'immagine: \(message) Tocca «Riprova download» qui sopra o chiedimelo di nuovo."
        }
        return "Cervello testo non ricaricato dopo l'immagine. Tocca «Riprova download» qui sopra."
    }

    func useCustomModel(id: String?) async {
        guard !isResponding else { return }
        customModelID = id
        UserDefaults.standard.set(id, forKey: "customBrainModelID")
        container = nil
        await prepare(model: model)
    }

    func switchModel(to selected: BrainModel) async {
        if customModelID != nil { customModelID = nil; UserDefaults.standard.removeObject(forKey: "customBrainModelID"); container = nil }
        guard !isResponding else { return }
        guard selected != model || container == nil else { return }
        await prepare(model: selected)
    }

    func respond(to prompt: String, kind: PromptKind = .normal) async throws -> String {
        guard !isResponding else {
            throw NSError(domain: "Jarvis", code: 3, userInfo: [NSLocalizedDescriptionKey: "Sto già pensando, aspetta la risposta."])
        }
        isResponding = true
        defer { isResponding = false }
        if container == nil { await prepare(model: model) }
        guard let container else {
            if case .failed(let message) = state { throw NSError(domain: "Jarvis", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
            throw NSError(domain: "Jarvis", code: 2, userInfo: [NSLocalizedDescriptionKey: "Modello non pronto."])
        }
        state = .thinking
        defer { state = .ready }
        // Anti-crash: sessione nuova a ogni turno sullo stesso modello già
        // caricato (niente ricaricamento). Temperatura e pensiero dipendono
        // dal tipo di richiesta: fatti precisi, idee libere, complessi ragionati.
        let capped: String = String(prompt.prefix(6000))
        let suffix: String = kind.thinking ? "\n/think" : "\n/no_think"
        let fullPrompt: String = capped + suffix
        let first: ChatSession = makeSession(container, kind: kind)
        let raw: String = try await first.respond(to: fullPrompt)
        await first.clear()
        var answer = Self.clean(raw)
        // Autocontrollo solo dove serve: risposte lunghe o complesse, non idee.
        let needsCheck: Bool = kind == .complex || (kind == .factual && answer.count > 280)
        if needsCheck {
            let check: ChatSession = makeSession(container, kind: .factual)
            var reviewPrompt: String = "Controlla questa risposta in italiano: correggi errori, numeri inventati, contraddizioni con la richiesta e frasi inutili. Rispondi solo con la versione corretta, breve, senza spiegare le correzioni.\n\nRichiesta e contesto:\n"
            reviewPrompt += String(capped.suffix(1800))
            reviewPrompt += "\n\nRisposta da controllare:\n"
            reviewPrompt += String(answer.prefix(1800))
            reviewPrompt += "\n/no_think"
            if let reviewed = try? await check.respond(to: reviewPrompt) {
                let cleaned = Self.clean(reviewed)
                // Accetta la revisione solo se non ha tagliato la risposta a metà.
                if cleaned.count >= 20 && cleaned.count * 5 >= answer.count * 2 { answer = cleaned }
            }
            await check.clear()
        }
        if answer.isEmpty {
            return "Non sono riuscito a formulare la risposta. Riprova con una frase più corta."
        }
        return answer
    }

    private static func clean(_ text: String) -> String {
        var result = text
        if let end = result.range(of: "</think>") {
            result = String(result[end.upperBound...])
        } else if result.contains("<think>") {
            // Pensiero troncato senza chiusura: non mostrarlo come risposta.
            return ""
        }
        result = result.replacingOccurrences(of: "<think>", with: "")
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
