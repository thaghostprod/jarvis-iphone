import Combine
import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

@MainActor
final class JarvisBrain: ObservableObject {
    enum State: Equatable {
        case idle, loading, ready, thinking
        case failed(String)
    }
    @Published private(set) var state: State = .idle
    private var session: ChatSession?
    static let modelID = "mlx-community/Josiefied-Qwen3-4B-Instruct-2507-abliterated-v1-4bit"

    func prepare() async {
        guard session == nil, state != .loading else { return }
        state = .loading
        do {
            let model = try await #huggingFaceLoadModelContainer(
                configuration: ModelConfiguration(id: Self.modelID)
            )
            session = ChatSession(
                model,
                instructions: "Sei Jarvis, assistente personale locale di alev. Rispondi solo in italiano, breve, diretto e utile. Ragiona prima di rispondere, usa memoria e contesto, distingui fatti e ipotesi, non inventare azioni eseguite o dati. Se non sai, dillo. Per problemi complessi dai piano in passi numerati."
            )
            state = .ready
        } catch {
            state = .failed("Modello locale non caricato: \(error.localizedDescription)")
        }
    }

    func respond(to prompt: String) async throws -> String {
        if session == nil { await prepare() }
        guard let session else {
            if case .failed(let message) = state { throw NSError(domain: "Jarvis", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
            throw NSError(domain: "Jarvis", code: 2, userInfo: [NSLocalizedDescriptionKey: "Modello non pronto."])
        }
        state = .thinking
        defer { state = .ready }
        // Qwen3 può ragionare a lungo: per Jarvis vogliamo risposte rapide.
        let raw = try await session.respond(to: prompt + "\n/no_think")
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
