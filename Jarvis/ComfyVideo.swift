import Foundation

enum ComfyVideo {
    static func generate(prompt: String, host: String) async -> String {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleanHost.hasPrefix("http") ? cleanHost : "http://\(cleanHost):8188"
        guard let url = URL(string: "\(base)/prompt") else { return "Indirizzo Ally non valido." }
        let seed = Int.random(in: 1...999_999_999)
        let workflow: [String: Any] = [
            "1": ["class_type": "UnetLoaderGGUF", "inputs": ["unet_name": "ltxv-2b-0.9.8-distilled-q8_0.gguf"]],
            "2": ["class_type": "CLIPLoaderGGUF", "inputs": ["clip_name": "t5xxl_fp16-q4_0.gguf", "type": "ltxv"]],
            "3": ["class_type": "VAELoader", "inputs": ["vae_name": "ltxv_0.9.5_vae_fp8_e4m3fn.safetensors"]],
            "4": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": "Vertical 9:16 clean 3D Pixar-like animation, huge main subject in foreground, one clear action, smooth continuous motion, no text. \(prompt)"]],
            "5": ["class_type": "CLIPTextEncode", "inputs": ["clip": ["2", 0], "text": "blurry, deformed, fused faces, extra limbs, tiny subject, empty background, text, watermark, static"]],
            "6": ["class_type": "LTXVConditioning", "inputs": ["positive": ["4", 0], "negative": ["5", 0], "frame_rate": 24.0]],
            "7": ["class_type": "EmptyLTXVLatentVideo", "inputs": ["width": 480, "height": 832, "length": 121, "batch_size": 1]],
            "8": ["class_type": "ModelSamplingLTXV", "inputs": ["model": ["1", 0], "latent": ["7", 0], "max_shift": 2.05, "base_shift": 0.95]],
            "9": ["class_type": "KSampler", "inputs": ["model": ["8", 0], "positive": ["6", 0], "negative": ["6", 1], "latent_image": ["7", 0], "seed": seed, "steps": 8, "cfg": 1.0, "sampler_name": "euler", "scheduler": "simple", "denoise": 1.0]],
            "10": ["class_type": "VAEDecodeTiled", "inputs": ["samples": ["9", 0], "vae": ["3", 0], "tile_size": 256, "overlap": 64, "temporal_size": 16, "temporal_overlap": 4]],
            "11": ["class_type": "CreateVideo", "inputs": ["images": ["10", 0], "fps": 24.0]],
            "12": ["class_type": "SaveVideo", "inputs": ["video": ["11", 0], "filename_prefix": "video/jarvis-iphone", "format": "mp4", "codec": "h264"]]
        ]
        do {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["prompt": workflow])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return "Comfy ha rifiutato generazione: \(String(data: data, encoding: .utf8) ?? "errore")"
            }
            return "Generazione video avviata sulla Ally: clip verticale 5 secondi, circa 4-5 minuti. Controlla Comfy per scaricarla."
        } catch {
            return "Ally non raggiungibile. Controlla Tailscale attivo, Comfy aperto e indirizzo Ally. Errore: \(error.localizedDescription)"
        }
    }
}
