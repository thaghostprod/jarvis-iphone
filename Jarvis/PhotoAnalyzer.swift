import Foundation
import UIKit
import Vision
import ImageIO

enum PhotoAnalyzer {
    // Normalizza orientamento e dimensione: foto ruotate si leggono dritte,
    // foto piccole vengono ingrandite per l'OCR, foto enormi ridotte per
    // non sprecare memoria.
    private static func normalized(_ image: UIImage) -> CGImage? {
        let maxSide: CGFloat = 2400
        let minSide: CGFloat = 1400
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image.cgImage }
        let longest = max(size.width, size.height)
        var scale: CGFloat = 1
        if longest > maxSide { scale = maxSide / longest }
        else if longest < minSide { scale = minSide / longest }
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let drawn = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return drawn.cgImage
    }

    static func analyze(_ image: UIImage) async -> String {
        guard let cg = normalized(image) else { return "Foto non leggibile." }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let textRequest = VNRecognizeTextRequest()
                textRequest.recognitionLevel = .accurate
                textRequest.recognitionLanguages = ["it-IT", "en-US"]
                textRequest.usesLanguageCorrection = true
                textRequest.minimumTextHeight = 0.008
                if #available(iOS 16.0, *) {
                    textRequest.revision = VNRecognizeTextRequestRevision3
                }
                let classifyRequest = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
                do { try handler.perform([textRequest, classifyRequest]) }
                catch {
                    continuation.resume(returning: "Analisi foto fallita: \(error.localizedDescription)")
                    return
                }
                // Testo in ordine di lettura: dall'alto in basso, poi sinistra-destra.
                let observations = (textRequest.results ?? []).sorted { a, b in
                    if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.02 {
                        return a.boundingBox.midY > b.boundingBox.midY
                    }
                    return a.boundingBox.minX < b.boundingBox.minX
                }
                let texts = observations.compactMap { $0.topCandidates(1).first?.string }
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let labels = (classifyRequest.results ?? [])
                    .filter { $0.confidence > 0.15 }
                    .prefix(8)
                    .map { "\($0.identifier) (\(Int($0.confidence * 100))%)" }
                var parts: [String] = []
                if !texts.isEmpty {
                    parts.append("Testo letto nella foto:\n" + texts.joined(separator: "\n"))
                } else {
                    parts.append("Non ho letto testo in questa foto: prova una foto più dritta, più vicina e con più luce.")
                }
                if !labels.isEmpty {
                    parts.append("Etichette Vision locale: " + labels.joined(separator: ", ") + ".")
                }
                parts.append("Nota onesta: è OCR/classificazione sul telefono, non una descrizione visiva completa tipo modello multimodale.")
                continuation.resume(returning: parts.joined(separator: "\n\n"))
            }
        }
    }
}
