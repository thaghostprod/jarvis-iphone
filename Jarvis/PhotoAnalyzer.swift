import Foundation
import UIKit
import Vision

enum PhotoAnalyzer {
    static func analyze(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "Foto non leggibile." }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let textRequest = VNRecognizeTextRequest()
                textRequest.recognitionLevel = .accurate
                textRequest.recognitionLanguages = ["it-IT", "en-US"]
                textRequest.usesLanguageCorrection = true
                let classifyRequest = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: cg, options: [:])
                do { try handler.perform([textRequest, classifyRequest]) }
                catch {
                    continuation.resume(returning: "Analisi foto fallita: \(error.localizedDescription)")
                    return
                }
                let texts = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                let labels = (classifyRequest.results ?? [])
                    .filter { $0.confidence > 0.15 }
                    .prefix(8)
                    .map { "\($0.identifier) (\(Int($0.confidence * 100))%)" }
                var parts: [String] = []
                if !labels.isEmpty { parts.append("Classificazione locale Vision: " + labels.joined(separator: ", ") + ".") }
                if !texts.isEmpty { parts.append("Testo letto nella foto:\n" + texts.joined(separator: "\n")) }
                if parts.isEmpty { parts.append("Vision locale non ha riconosciuto etichette o testo con sicurezza sufficiente.") }
                parts.append("Nota onesta: è OCR/classificazione sul telefono, non una descrizione visiva completa tipo modello multimodale.")
                continuation.resume(returning: parts.joined(separator: "\n\n"))
            }
        }
    }
}
