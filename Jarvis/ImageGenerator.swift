import Combine
import Foundation
import MLX
import UIKit

// Generatore immagini locale su iPhone: SDXL Turbo via MLX, nessun filtro
// cloud e nessun blocco del prompt dentro Jarvis. Prima generazione scarica
// il modello in Wi-Fi; poi gira sul telefono.
@MainActor
final class LocalImageGenerator: ObservableObject {
    @Published private(set) var isGenerating = false
    @Published private(set) var status = ""
    @Published var image: UIImage?

    private var configuration = StableDiffusionConfiguration.presetSDXLTurbo
    private var isCustom = false

    func useCustomModel(directory: URL?, name: String?) {
        if let directory, let name {
            configuration = .customSDXL(directory: directory, name: name)
            isCustom = true
        } else {
            configuration = .presetSDXLTurbo
            isCustom = false
        }
    }

    func generate(prompt: String) async -> String {
        guard !isGenerating else { return "Sto già generando un'immagine, aspetta." }
        isGenerating = true
        status = "Preparo modello immagini locale…"
        defer {
            isGenerating = false
            status = ""
            Memory.cacheLimit = 256 * 1024 * 1024
        }
        // iPhone: memoria stretta, quantizza e conserva.
        Memory.cacheLimit = 1 * 1024 * 1024
        Memory.memoryLimit = 3 * 1024 * 1024 * 1024
        let loadConfiguration = LoadConfiguration(float16: true, quantize: true)
        do {
            status = isCustom ? "Carico il tuo modello immagini locale…" : "Scarico/carico SDXL Turbo locale (prima volta in Wi-Fi)…"
            if !isCustom { do {
                try await configuration.download { progress in
                    let percent = Int(progress.fractionCompleted * 100)
                    Task { @MainActor in
                        if percent < 100 { self.status = "Scarico modello immagini locale: \(percent)% (Wi-Fi, telefono in carica)" }
                    }
                }
            } catch {
                let nsError = error as NSError
                if !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorNotConnectedToInternet) {
                    throw error
                }
            } }
            let container = try ModelContainer<TextToImageGenerator>.createTextToImageGenerator(
                configuration: configuration, loadConfiguration: loadConfiguration)
            await container.setConserveMemory(true)
            status = "Genero immagine in locale…"
            let activeConfiguration = configuration
            let activeCustom = isCustom
            let generated: CGImage? = try await container.performTwoStage { generator in
                var parameters = activeConfiguration.defaultParameters()
                parameters.prompt = prompt
                parameters.negativePrompt = ""
                parameters.steps = activeCustom ? 12 : 2
                if activeCustom { parameters.cfgWeight = 6 }
                let latents: DenoiseIterator? = generator.generateLatents(parameters: parameters)
                return (generator.detachedDecoder(), latents)
            } second: { decoder, latents in
                guard let latents else { return nil }
                var lastXt: MLXArray?
                for xt in latents {
                    lastXt = nil
                    eval(xt)
                    lastXt = xt
                }
                guard let lastXt else { return nil }
                let raster = (decoder(lastXt) * 255).asType(.uint8).squeezed()
                return SDImage(raster).asCGImage()
            }
            guard let generated else { return "Immagine non generata, riprova." }
            image = UIImage(cgImage: generated)
            return "Immagine generata in locale sul tuo iPhone. Tocca Salva per metterla nelle Foto."
        } catch {
            return "Generatore immagini locale fallito: \(error.localizedDescription). Controlla Wi-Fi e spazio libero, poi riprova."
        }
    }
}
