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

@MainActor
final class JarvisBrain: ObservableObject {
    enum State: Equatable {
        case idle, loading, ready, thinking
        case failed(String)
    }
    @Published private(set) var state: State = .idle
    @Published private(set) var model: BrainModel = .uncensored4B
    @Published private(set) var customModelID: String? = UserDefaults.standard.string(forKey: "customBrainModelID")
    private var session: ChatSession?
    private var isResponding = false
    private var isPreparing = false

    func prepare(model selected: BrainModel = .uncensored4B) async {
        if isPreparing { return }
        if session != nil && model == selected && customModelID == nil { return }
        isPreparing = true
        defer { isPreparing = false }
        model = selected
        session = nil
        state = .loading
        do {
            let container = try await #huggingFaceLoadModelContainer(
                configuration: ModelConfiguration(id: customModelID ?? selected.modelID)
            )
            session = ChatSession(
                container,
                instructions: "Sei Jarvis, assistente personale locale di alev. Rispondi solo in italiano, breve, diretto e utile. Ragiona prima di rispondere, usa memoria e contesto, distingui fatti e ipotesi, non inventare azioni eseguite o dati. Se non sai, dillo. Per problemi complessi dai piano in passi numerati.",
                generateParameters: GenerateParameters(maxTokens: 320, maxKVSize: 2048, temperature: 0.6)
            )
            state = .ready
        } catch {
            state = .failed("Modello locale non caricato: \(error.localizedDescription)")
        }
    }

    func unloadForImageGeneration() {
        guard !isResponding else { return }
        session = nil
        state = .idle
    }

    func useCustomModel(id: String?) async {
        guard !isResponding else { return }
        customModelID = id
        UserDefaults.standard.set(id, forKey: "customBrainModelID")
        session = nil
        await prepare(model: model)
    }

    func switchModel(to selected: BrainModel) async {
        if customModelID != nil { customModelID = nil; UserDefaults.standard.removeObject(forKey: "customBrainModelID"); session = nil }
        guard !isResponding else { return }
        guard selected != model || session == nil else { return }
        await prepare(model: selected)
    }

    func respond(to prompt: String) async throws -> String {
        guard !isResponding else {
            throw NSError(domain: "Jarvis", code: 3, userInfo: [NSLocalizedDescriptionKey: "Sto già pensando, aspetta la risposta."])
        }
        isResponding = true
        defer { isResponding = false }
        if session == nil { await prepare(model: model) }
        guard let session else {
            if case .failed(let message) = state { throw NSError(domain: "Jarvis", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
            throw NSError(domain: "Jarvis", code: 2, userInfo: [NSLocalizedDescriptionKey: "Modello non pronto."])
        }
        state = .thinking
        defer { state = .ready }
        // Anti-crash: ChatSession accumula storia e KV cache a ogni turno.
        // La svuotiamo sempre: il contesto utile è già nel prompt, limitato.
        await session.clear()
        let capped = String(prompt.prefix(6000))
        let raw = try await session.respond(to: capped + "\n/no_think")
        await session.clear()
        return Self.clean(raw)
    }

    private static func clean(_ text: String) -> String {
        var result = text
        if let end = result.range(of: "</think>") {
            result = String(result[end.upperBound...])
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
