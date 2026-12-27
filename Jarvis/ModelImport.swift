import Combine
import Foundation

// Import modelli dell'utente: cartelle modello immagini in formato
// diffusers (unet/, text_encoder/, text_encoder_2/, vae/, scheduler/,
// tokenizer/, tokenizer_2/) copiate in Documenti/JarvisModels.
@MainActor
final class ModelImportStore: ObservableObject {
    @Published private(set) var imageModels: [String] = []
    @Published var selectedImageModel: String? {
        didSet { UserDefaults.standard.set(selectedImageModel, forKey: "selectedImageModel") }
    }
    @Published var message = ""
    @Published private(set) var isImporting = false

    static let requiredFiles = [
        "unet/config.json", "unet/diffusion_pytorch_model.safetensors",
        "text_encoder/config.json", "text_encoder/model.safetensors",
        "text_encoder_2/config.json", "text_encoder_2/model.safetensors",
        "vae/config.json", "vae/diffusion_pytorch_model.safetensors",
        "scheduler/scheduler_config.json",
        "tokenizer/vocab.json", "tokenizer/merges.txt",
        "tokenizer_2/vocab.json", "tokenizer_2/merges.txt",
    ]

    init() {
        selectedImageModel = UserDefaults.standard.string(forKey: "selectedImageModel")
        refresh()
    }

    var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("JarvisModels", isDirectory: true)
    }

    func directory(for name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }

    func refresh() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let items = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        imageModels = items.filter { name in
            Self.requiredFiles.allSatisfy {
                FileManager.default.fileExists(atPath: directory(for: name).appendingPathComponent($0).path)
            }
        }.sorted()
        if let selected = selectedImageModel, !imageModels.contains(selected) {
            selectedImageModel = nil
        }
    }

    func importFolder(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let missing = Self.requiredFiles.filter {
            !FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
        }
        guard missing.isEmpty else {
            message = "Cartella non valida: mancano \(missing.prefix(3).joined(separator: ", "))\(missing.count > 3 ? " e altri \(missing.count - 3) file" : ""). Serve un modello SDXL in formato diffusers."
            return
        }
        let destination = directory(for: name)
        isImporting = true
        message = "Importo «\(name)»… può metterci qualche minuto, non chiudere Jarvis."
        Task.detached(priority: .userInitiated) {
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: url, to: destination)
                await MainActor.run {
                    self.isImporting = false
                    self.refresh()
                    self.selectedImageModel = name
                    self.message = "Modello immagini «\(name)» importato e selezionato."
                }
            } catch {
                await MainActor.run {
                    self.isImporting = false
                    self.message = "Import fallito: \(error.localizedDescription)"
                }
            }
        }
    }

    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: directory(for: name))
        if selectedImageModel == name { selectedImageModel = nil }
        refresh()
        message = "Modello «\(name)» eliminato."
    }
}
