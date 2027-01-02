import Foundation
import Photos

// Modelli video sulla ROG Ally (Comfy via Tailscale). Tempi reali misurati
// sulla Ally: LTX circa 4-5 minuti, Wan molto più lento.
enum AllyVideoModel: String, CaseIterable, Identifiable {
    case ltx
    case wan22
    case wan21

    var id: String { rawValue }
    var label: String {
        switch self {
        case .ltx: return "LTX 2B (veloce)"
        case .wan22: return "Wan2.2 5B (lento)"
        case .wan21: return "Wan2.1 1.3B (molto lento)"
        }
    }
    var detail: String {
        switch self {
        case .ltx: return "Clip 5s 480×832, circa 4-5 minuti sulla Ally"
        case .wan22: return "Clip ~3s, circa 25-35 minuti sulla Ally"
        case .wan21: return "Clip ~3s, può superare i 40 minuti sulla Ally"
        }
    }
    var timeoutSeconds: TimeInterval {
        switch self {
        case .ltx: return 25 * 60
        case .wan22: return 75 * 60
        case .wan21: return 100 * 60
        }
    }
}

struct ComfyResult {
    let message: String
    let videoURL: URL?
}

enum ComfyVideo {
    static func baseURL(host: String) -> String {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("http") { return clean }
        return "http://\(clean):8188"
    }

    // Verifica raggiungibilità vera prima di promettere qualsiasi cosa.
    static func checkReachable(host: String) async -> String? {
        let base = baseURL(host: host)
        guard let url = URL(string: "\(base)/system_stats") else {
            return "Indirizzo Ally non valido: \(host)"
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "GET"
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return "Comfy risponde con errore HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) all'indirizzo \(base). Controlla che Comfy sia aperto sulla Ally."
            }
            return nil
        } catch {
            return "Ally/Comfy non raggiungibile a \(base). Controlla: Tailscale attivo su iPhone e Ally, Ally accesa, Comfy aperto, indirizzo giusto in Impostazioni Jarvis. Errore: \(error.localizedDescription)"
        }
    }

    private static func workflow(prompt: String, model: AllyVideoModel, wanVAE: String?) -> [String: Any]? {
        let seed = Int.random(in: 1...999_999_999)
        let positive = "Vertical 9:16 clean 3D Pixar-like animation, huge main subject in foreground, one clear action, smooth continuous motion, no text. \(prompt)"
        let negative = "blurry, deformed, fused faces, extra limbs, tiny subject, empty background, text, watermark, static"
        switch model {
        case .ltx:
            return [
                "1": ["class_type": "UnetLoaderGGUF", "inputs": ["unet_name": "ltxv-2b-0.9.8-distilled-q8_0.gguf"]],
                "2": ["class_type": "CLIPLoaderGGUF", "inputs": ["clip_name": "t5xxl_fp16-q4_0.gguf", "type": "ltxv"]],
                "3": ["class_type": "VAELoader", "inputs": ["vae_name": "ltxv_0.9.5_vae_fp8_e4m3fn.safetensors"]],
                "4": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": positive]],
                "5": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": negative]],
                "6": ["class_type": "LTXVConditioning", "inputs": ["positive": ["4", 0], "negative": ["5", 0], "frame_rate": 24.0]],
                "7": ["class_type": "EmptyLTXVLatentVideo", "inputs": ["width": 480, "height": 832, "length": 121, "batch_size": 1]],
                "8": ["class_type": "ModelSamplingLTXV", "inputs": ["model": ["1", 0], "latent": ["7", 0], "max_shift": 2.05, "base_shift": 0.95]],
                "9": ["class_type": "KSampler", "inputs": ["model": ["8", 0], "positive": ["6", 0], "negative": ["6", 1], "latent_image": ["7", 0], "seed": seed, "steps": 8, "cfg": 1.0, "sampler_name": "euler", "scheduler": "simple", "denoise": 1.0]],
                "10": ["class_type": "VAEDecodeTiled", "inputs": ["samples": ["9", 0], "vae": ["3", 0], "tile_size": 256, "overlap": 64, "temporal_size": 16, "temporal_overlap": 4]],
                "11": ["class_type": "CreateVideo", "inputs": ["images": ["10", 0], "fps": 24.0]],
                "12": ["class_type": "SaveVideo", "inputs": ["video": ["11", 0], "filename_prefix": "video/jarvis-iphone", "format": "mp4", "codec": "h264"]],
            ]
        case .wan22, .wan21:
            guard let wanVAE else { return nil }
            let unet = model == .wan22 ? "Wan2.2-TI2V-5B-Q4_K_M.gguf" : "Wan2.1-T2V-1.3B-Q4_K_M.gguf"
            let steps = model == .wan22 ? 20 : 15
            return [
                "1": ["class_type": "UnetLoaderGGUF", "inputs": ["unet_name": unet]],
                "2": ["class_type": "CLIPLoaderGGUF", "inputs": ["clip_name": "umt5-xxl-encoder-Q4_K_M.gguf", "type": "wan"]],
                "3": ["class_type": "VAELoader", "inputs": ["vae_name": wanVAE]],
                "4": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": positive]],
                "5": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": negative]],
                "7": ["class_type": "EmptyHunyuanLatentVideo", "inputs": ["width": 480, "height": 832, "length": 49, "batch_size": 1]],
                "9": ["class_type": "KSampler", "inputs": ["model": ["1", 0], "positive": ["4", 0], "negative": ["5", 0], "latent_image": ["7", 0], "seed": seed, "steps": steps, "cfg": 5.0, "sampler_name": "uni_pc", "scheduler": "simple", "denoise": 1.0]],
                "10": ["class_type": "VAEDecodeTiled", "inputs": ["samples": ["9", 0], "vae": ["3", 0], "tile_size": 256, "overlap": 64, "temporal_size": 16, "temporal_overlap": 4]],
                "11": ["class_type": "CreateVideo", "inputs": ["images": ["10", 0], "fps": 16.0]],
                "12": ["class_type": "SaveVideo", "inputs": ["video": ["11", 0], "filename_prefix": "video/jarvis-iphone", "format": "mp4", "codec": "h264"]],
            ]
        }
    }

    // Trova il nome vero della VAE Wan presente su Comfy (2.1 e 2.2 non
    // vanno mischiate). Se non c'è, errore chiaro invece di workflow finto.
    private static func findWanVAE(base: String, model: AllyVideoModel) async -> String? {
        if model == .wan21 { return "wan_2.1_vae.safetensors" }
        guard let url = URL(string: "\(base)/object_info/VAELoader") else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let node = json["VAELoader"] as? [String: Any],
              let input = node["input"] as? [String: Any],
              let required = input["required"] as? [String: Any],
              let vaeName = required["vae_name"] as? [Any],
              let options = vaeName.first as? [String] else { return nil }
        return options.first { name in
            let n = name.lowercased()
            return n.contains("wan") && (n.contains("2.2") || n.contains("22"))
        }
    }

    static func generate(prompt: String, host: String, model: AllyVideoModel,
                         onStatus: @escaping @MainActor (String) -> Void) async -> ComfyResult {
        let base = baseURL(host: host)
        if let problem = await checkReachable(host: host) {
            return ComfyResult(message: problem, videoURL: nil)
        }
        var wanVAE: String? = nil
        if model != .ltx {
            wanVAE = await findWanVAE(base: base, model: model)
            if wanVAE == nil {
                return ComfyResult(message: "VAE Wan2.2 non trovata su Comfy: il modello \(model.label) non può partire. Usa LTX oppure controlla i file VAE sulla Ally.", videoURL: nil)
            }
        }
        guard let workflow = workflow(prompt: prompt, model: model, wanVAE: wanVAE),
              let url = URL(string: "\(base)/prompt") else {
            return ComfyResult(message: "Workflow video non costruibile per \(model.label).", videoURL: nil)
        }
        await onStatus("Invio generazione \(model.label) alla Ally…")
        let promptID: String
        do {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["prompt": workflow])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return ComfyResult(message: "Comfy ha rifiutato la generazione: \(String(data: data, encoding: .utf8) ?? "errore sconosciuto")", videoURL: nil)
            }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let id = json?["prompt_id"] as? String else {
                return ComfyResult(message: "Comfy non ha restituito l'id della generazione.", videoURL: nil)
            }
            promptID = id
        } catch {
            return ComfyResult(message: "Invio a Comfy fallito: \(error.localizedDescription). Controlla Tailscale e Comfy aperto.", videoURL: nil)
        }

        // Polling stato finché il video è pronto, poi download in chat.
        // iOS sospende l'app in background: Jarvis va tenuto aperto.
        let started = Date()
        while Date().timeIntervalSince(started) < model.timeoutSeconds {
            let minutes = Int(Date().timeIntervalSince(started) / 60)
            await onStatus("Genero sulla Ally con \(model.label)… \(minutes) min. Tieni Jarvis aperto.")
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let historyURL = URL(string: "\(base)/history/\(promptID)"),
                  let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: historyURL, timeoutInterval: 10)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let entry = json[promptID] as? [String: Any] else { continue }
            if let status = entry["status"] as? [String: Any],
               let statusStr = status["status_str"] as? String, statusStr == "error" {
                return ComfyResult(message: "Generazione fallita su Comfy (errore nel workflow \(model.label)). Controlla Comfy sulla Ally per il dettaglio.", videoURL: nil)
            }
            guard let outputs = entry["outputs"] as? [String: Any] else { continue }
            for (_, value) in outputs {
                guard let node = value as? [String: Any] else { continue }
                for key in ["videos", "gifs", "images"] {
                    guard let files = node[key] as? [[String: Any]] else { continue }
                    for file in files {
                        guard let filename = file["filename"] as? String,
                              filename.lowercased().hasSuffix(".mp4") else { continue }
                        let subfolder = file["subfolder"] as? String ?? ""
                        let type = file["type"] as? String ?? "output"
                        return await download(base: base, filename: filename, subfolder: subfolder, type: type, model: model)
                    }
                }
            }
        }
        return ComfyResult(message: "Tempo scaduto in attesa del video \(model.label). La generazione potrebbe continuare su Comfy: controlla la Ally, il file resta lì.", videoURL: nil)
    }

    private static func download(base: String, filename: String, subfolder: String, type: String, model: AllyVideoModel) async -> ComfyResult {
        var components = URLComponents(string: "\(base)/view")
        components?.queryItems = [
            URLQueryItem(name: "filename", value: filename),
            URLQueryItem(name: "subfolder", value: subfolder),
            URLQueryItem(name: "type", value: type),
        ]
        guard let url = components?.url else {
            return ComfyResult(message: "Video pronto su Comfy (\(filename)) ma indirizzo di download non valido.", videoURL: nil)
        }
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return ComfyResult(message: "Video pronto su Comfy (\(filename)) ma download fallito (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).", videoURL: nil)
            }
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let destination = docs.appendingPathComponent(filename)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: tempURL, to: destination)
            let saved = await saveToPhotos(destination)
            return ComfyResult(
                message: "Video \(model.label) pronto e scaricato in chat.\(saved ? " Salvato anche nelle Foto." : " Non salvato nelle Foto: permesso negato o errore, ma lo vedi qui sopra.")",
                videoURL: destination)
        } catch {
            return ComfyResult(message: "Video pronto su Comfy (\(filename)) ma download fallito: \(error.localizedDescription)", videoURL: nil)
        }
    }

    private static func saveToPhotos(_ url: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}
