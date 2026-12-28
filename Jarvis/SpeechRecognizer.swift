import Combine
import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechRecognizer: NSObject, ObservableObject {
    @Published private(set) var isListening = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "it-IT"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    private var finalHandler: ((String) -> Void)?
    private var retriedActivation = false
    func toggle(onFinal: @escaping (String) -> Void) {
        finalHandler = onFinal
        isListening ? stopAndSend() : start()
    }
    func startListening(onFinal: @escaping (String) -> Void) {
        finalHandler = onFinal
        if !isListening { start() }
    }
    // Vocale stile WhatsApp: tieni premuto, rilascia per inviare.
    func startHold(onFinal: @escaping (String) -> Void) {
        finalHandler = onFinal
        if !isListening { start() }
    }
    func releaseAndSend() {
        if isListening { stopAndSend() }
    }
    func cancelRecording() { cancel() }

    private func start() {
        retriedActivation = false
        errorMessage = nil
        transcript = ""
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.errorMessage = "Permesso riconoscimento vocale negato. Attivalo in Impostazioni > Jarvis."
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    Task { @MainActor in
                        guard granted else {
                            self.errorMessage = "Permesso microfono negato. Attivalo in Impostazioni > Jarvis."
                            return
                        }
                        self.beginRecording()
                    }
                }
            }
        }
    }

    private func beginRecording() {
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Riconoscimento italiano non disponibile su questo iPhone."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            errorMessage = "Modello vocale italiano locale non disponibile. Scarica la dettatura italiana in Impostazioni > Generali > Tastiera."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request
            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    if error != nil { self.stopAudioOnly() }
                }
            }
        } catch {
            stopAudioOnly()
            if !retriedActivation {
                retriedActivation = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    self.beginRecording()
                }
            } else {
                errorMessage = "Microfono non avviato: chiudi altre app che usano audio e riprova."
            }
        }
    }

    private func stopAndSend() {
        let final = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudioOnly()
        if !final.isEmpty { finalHandler?(final) }
    }

    func cancel() { stopAudioOnly(); transcript = "" }

    private func stopAudioOnly() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
