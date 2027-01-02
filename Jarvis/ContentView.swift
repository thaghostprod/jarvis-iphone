import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ContentView: View {
    @StateObject private var brain = JarvisBrain()
    @StateObject private var speech = SpeechRecognizer()
    @StateObject private var speaker = Speaker()
    @StateObject private var notes = NotesStore()
    @StateObject private var memory = MemoryStore()
    @StateObject private var imageGenerator = LocalImageGenerator()
    @StateObject private var modelImport = ModelImportStore()
    @State private var showModels = false
    @State private var showFolderImporter = false
    @State private var customBrainInput = ""
    @State private var messages: [ChatMessage] = [.init(role: .jarvis, text: "Ciao alev. Jarvis completo pronto. Di' aiuto per i comandi.")]
    @State private var input = ""
    @State private var voiceEnabled = true
    @State private var ultronMode = false
    @State private var videoIdeasMode = false
    @State private var continuousMode = false
    @State private var showSettings = false
    @State private var holdActive = false
    @State private var holdLocked = false
    @State private var holdCancelArmed = false
    @State private var holdStart: Date?
    @State private var holdDrag: CGSize = .zero
    @State private var pressStart: Date?
    @State private var pressOnLocked = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var lastVideoURL: URL?
    @State private var videoStatus = ""
    @AppStorage("jarvis.conversationSummary") private var conversationSummary = ""
    @AppStorage("jarvis.allyAddress") private var allyAddress = "100.112.2.31"
    @AppStorage("jarvis.brainModel") private var brainModelRaw = BrainModel.uncensored4B.rawValue
    @AppStorage("jarvis.voiceStyle") private var voiceStyleRaw = VoiceStyle.professionale.rawValue
    @AppStorage("jarvis.builtinImageModel") private var builtinImageModelRaw = BuiltinImageModel.sdxlTurbo.rawValue
    @AppStorage("jarvis.allyVideoModel") private var allyVideoModelRaw = AllyVideoModel.ltx.rawValue
    private var selectedBuiltinImageModel: BuiltinImageModel { BuiltinImageModel(rawValue: builtinImageModelRaw) ?? .sdxlTurbo }
    private var selectedAllyVideoModel: AllyVideoModel { AllyVideoModel(rawValue: allyVideoModelRaw) ?? .ltx }
    private var selectedBrain: BrainModel { BrainModel(rawValue: brainModelRaw) ?? .uncensored4B }
    private var selectedVoice: VoiceStyle { VoiceStyle(rawValue: voiceStyleRaw) ?? .professionale }
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var inputFocused: Bool
    private let reminders = ReminderService()
    private let calendarContacts = CalendarContactsService()

    var body: some View {
        ZStack {
            LinearGradient(colors: [ultronMode ? Color(red: 0.12, green: 0.01, blue: 0.01) : Color(red: 0.08, green: 0.01, blue: 0.16), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 12) {
                header
                dashboard
                quickActions
                if case .failed = brain.state {
                    Button("Riprova download \(selectedBrain.label) in Wi-Fi") { Task { await brain.prepare(model: selectedBrain) } }
                        .font(.headline).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
                        .background(accent, in: Capsule())
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(messages) { message in bubble(message).id(message.id) }
                            if speech.isListening && !speech.transcript.isEmpty { bubble(.init(role: .user, text: speech.transcript)) }
                        }.padding(.horizontal)
                    }.onChange(of: messages.count) { _, _ in
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                if let error = speech.errorMessage { Text(error).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                if imageGenerator.isGenerating {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text(imageGenerator.status).font(.caption.bold()).foregroundStyle(.white.opacity(0.85))
                    }.padding(.horizontal)
                }
                if let generated = imageGenerator.image {
                    VStack(spacing: 8) {
                        Image(uiImage: generated).resizable().scaledToFit()
                            .frame(maxHeight: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(accent.opacity(0.55)))
                        HStack(spacing: 10) {
                            Button {
                                UIImageWriteToSavedPhotosAlbum(generated, nil, nil, nil)
                                messages.append(.init(role: .jarvis, text: "Immagine salvata nelle Foto."))
                            } label: { Label("Salva nelle Foto", systemImage: "square.and.arrow.down").font(.caption.bold()) }
                            Button {
                                imageGenerator.image = nil
                            } label: { Label("Chiudi", systemImage: "xmark.circle").font(.caption.bold()) }
                        }.foregroundStyle(.white)
                    }.padding(.horizontal)
                }
                if !videoStatus.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text(videoStatus).font(.caption.bold()).foregroundStyle(.white.opacity(0.85))
                    }.padding(.horizontal)
                }
                if let lastVideoURL {
                    VStack(spacing: 8) {
                        VideoPlayer(player: AVPlayer(url: lastVideoURL))
                            .frame(maxHeight: 380)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(accent.opacity(0.55)))
                        Button { self.lastVideoURL = nil } label: {
                            Label("Chiudi video", systemImage: "xmark.circle").font(.caption.bold())
                        }.foregroundStyle(.white)
                    }.padding(.horizontal)
                }
                composerBar
            }.padding(.vertical, 10)
        }
        .preferredColorScheme(.dark)
        .task { voiceEnabled = selectedVoice != .muta; await brain.prepare(model: selectedBrain); checkIntentListening() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { checkIntentListening() } }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await analyzePhoto(item) }
        }
        .sheet(isPresented: $showSettings) { settings }
        .sheet(isPresented: $showModels) { modelsSheet }
        .fileImporter(isPresented: $showFolderImporter, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { modelImport.importFolder(url) }
        }
    }

    private var accent: Color { ultronMode ? .red : Color(red: 0.72, green: 0.28, blue: 1.0) }
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(ultronMode ? "ULTRON" : "JARVIS").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(accent)
                Text(statusText).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            PhotosPicker(selection: $selectedPhoto, matching: .images) { Image(systemName: "photo.on.rectangle").foregroundStyle(accent) }
            Button { showSettings = true } label: { Image(systemName: "gearshape.fill").foregroundStyle(accent) }
            Toggle("Voce", isOn: $voiceEnabled).labelsHidden().tint(accent)
        }.padding(.horizontal)
    }

    private var modelsSheet: some View {
        NavigationStack {
            List {
                Section("Modelli immagini iPhone (scaricabili in app)") {
                    ForEach(BuiltinImageModel.allCases) { option in
                        Button {
                            builtinImageModelRaw = option.rawValue
                            modelImport.selectedImageModel = nil
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(option.label)
                                    Text(option.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if modelImport.selectedImageModel == nil && selectedBuiltinImageModel == option { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    Text("Onesto: Turbo e SD 2.1 sono modelli base senza filtro cloud e senza blocco prompt in Jarvis, ma NON sono checkpoint uncensored. Un vero modello uncensored lo importi qui sotto come cartella diffusers: quello gira davvero senza restrizioni del modello.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(modelImport.imageModels, id: \.self) { name in
                        HStack {
                            Button(name) { modelImport.selectedImageModel = name }
                            Spacer()
                            if modelImport.selectedImageModel == name { Image(systemName: "checkmark") }
                            Button(role: .destructive) { modelImport.delete(name) } label: { Image(systemName: "trash") }
                        }
                    }
                    Button {
                        showFolderImporter = true
                    } label: { Label("Importa cartella modello SDXL…", systemImage: "folder.badge.plus") }
                    Text("Formato diffusers: cartella con unet, text_encoder, text_encoder_2, vae, scheduler, tokenizer, tokenizer_2. Un singolo file .safetensors checkpoint non basta da solo.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Modelli video Ally (Comfy via Tailscale)") {
                    ForEach(AllyVideoModel.allCases) { option in
                        Button { allyVideoModelRaw = option.rawValue } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(option.label)
                                    Text(option.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedAllyVideoModel == option { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    Text("Il video finito viene scaricato in chat e salvato nelle Foto. Tieni Jarvis aperto durante la generazione: iOS lo sospende in background.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Cervello personalizzato") {
                    TextField("ID Hugging Face modello MLX, es. mlx-community/…", text: $customBrainInput)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Usa questo cervello") {
                        let id = customBrainInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !id.isEmpty else { return }
                        Task { await brain.useCustomModel(id: id) }
                        showModels = false
                    }
                    if brain.customModelID != nil {
                        Button("Torna ai cervelli inclusi", role: .destructive) {
                            Task { await brain.useCustomModel(id: nil) }
                            showModels = false
                        }
                    }
                    Text("Solo modelli MLX compatibili iPhone (4-bit consigliati). Un modello troppo grande può chiudere l'app.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !modelImport.message.isEmpty {
                    Section { Text(modelImport.message).font(.footnote) }
                }
            }
            .navigationTitle("Modelli")
            .toolbar { Button("Chiudi") { showModels = false } }
        }
    }

    private var dashboard: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(BrainModel.allCases) { option in
                    Button {
                        brainModelRaw = option.rawValue
                        messages.append(.init(role: .jarvis, text: "Cervello: \(option.label). \(option.detail). Carico in locale, in Wi-Fi se deve scaricarlo."))
                        Task { await brain.switchModel(to: option) }
                    } label: {
                        Label("\(option.label) — \(option.detail)", systemImage: option == selectedBrain ? "checkmark.circle.fill" : "brain.head.profile")
                    }
                }
            } label: {
                statusCard("CERVELLO", selectedBrain.label, "brain.head.profile", interactive: true)
            }
            statusCard("MEMORIA", "\(memory.items.count) ricordi", "memorychip")
            statusCard("ALLY", "Comfy video", "desktopcomputer")
            Menu {
                ForEach(VoiceStyle.allCases) { option in
                    Button {
                        voiceStyleRaw = option.rawValue
                        voiceEnabled = option != .muta
                        messages.append(.init(role: .jarvis, text: speaker.voiceDescription(for: option)))
                        if option == .muta { speaker.stop() }
                        else { speaker.speak("Voce \(option.label) attiva, alev. Così suono io.", style: option) }
                    } label: {
                        Label("\(option.label) — \(option.detail)", systemImage: option == selectedVoice ? "checkmark.circle.fill" : "waveform")
                    }
                }
            } label: {
                statusCard("VOCE", voiceEnabled ? selectedVoice.label : "Muta", "waveform", interactive: true)
            }
        }.padding(.horizontal)
    }
    private func statusCard(_ title: String, _ value: String, _ icon: String, interactive: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(accent)
            Text(title).font(.caption2.bold()).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 3) {
                Text(value).font(.caption.bold()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
                if interactive {
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(accent)
                }
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 9)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(accent.opacity(interactive ? 0.65 : 0.35)))
    }
    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                quickButton("Briefing", "sun.max.fill") { Task { await send("briefing") } }
                quickButton("Idee video", "sparkles") { Task { await send("idee video virali per ofc_alev_") } }
                quickButton("Genera video", "film.fill") { input = "genera video "; inputFocused = true }
                quickButton("Genera immagine", "photo.fill") { input = "genera immagine "; inputFocused = true }
                quickButton("Modelli", "shippingbox.fill") { showModels = true }
                quickButton("Memoria", "memorychip") { Task { await send("cosa ricordi") } }
                quickButton(continuousMode ? "Stop mani libere" : "Mani libere", "ear.fill") { toggleContinuous() }
                quickButton(ultronMode ? "Jarvis" : "Ultron", "eye.fill") { setUltron(!ultronMode) }
            }.padding(.horizontal)
        }
    }
    private func quickButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(accent.opacity(0.22), in: Capsule())
                .overlay(Capsule().stroke(accent.opacity(0.55)))
        }
    }
    private func setUltron(_ on: Bool) {
        ultronMode = on
        if on {
            messages.append(.init(role: .jarvis, text: "ULTRON attivo. \(speaker.voiceDescription(for: .ultron)). Tono freddo, niente cortesie inutili. Di' «modalità Jarvis» per tornare."))
            if voiceEnabled { speaker.speak("Ultron attivo. Parla, umano.", style: .ultron) }
        } else {
            messages.append(.init(role: .jarvis, text: "Modalità Jarvis ripristinata. \(speaker.voiceDescription(for: selectedVoice))."))
            if voiceEnabled { speaker.speak("Jarvis attivo, alev.", style: selectedVoice) }
        }
    }
    private func toggleContinuous() {
        continuousMode.toggle()
        if continuousMode {
            speaker.stop()
            speech.startListening { text in Task { await send(text) } }
        } else { speech.cancel() }
    }
    private var statusText: String {
        switch brain.state {
        case .idle: return "Locale · modello da caricare"
        case .loading: return "Scarico/carico \(selectedBrain.label) locale…"
        case .ready: return videoIdeasMode ? "Modalità idee video ofc_alev_" : "Locale · \(selectedBrain.label) · italiano"
        case .thinking: return "Sto pensando in locale…"
        case .failed(let message): return message
        }
    }
    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 42) }
            Text(message.text).foregroundStyle(.white).padding(12)
                .background(message.role == .user ? accent.opacity(0.28) : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(accent.opacity(0.35)))
                .textSelection(.enabled)
            if message.role == .jarvis { Spacer(minLength: 42) }
        }
    }
    // Barra unica stile WhatsApp: campo testo e microfono integrati.
    private var composerBar: some View {
        VStack(spacing: 6) {
            if holdActive || holdLocked {
                Text(voiceNoteHint)
                    .font(.caption.bold()).foregroundStyle(holdCancelArmed ? .red : .white.opacity(0.85))
            }
            HStack(alignment: .bottom, spacing: 8) {
                if holdActive || holdLocked {
                    voiceNoteBar
                } else {
                    TextField("Scrivi a Jarvis…", text: $input, axis: .vertical)
                        .focused($inputFocused).lineLimit(1...4)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(accent.opacity(0.35)))
                        .foregroundStyle(.white)
                }
                if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !holdActive && !holdLocked {
                    Button {
                        let text = input; input = ""; inputFocused = false
                        Task { await send(text) }
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 46, height: 46).background(accent, in: Circle())
                    }
                    .disabled(brain.state == .thinking)
                } else {
                    micButton
                }
            }
            .padding(.horizontal)
        }
    }
    private var micButton: some View {
        ZStack(alignment: .trailing) {
            HologramCore(accent: speech.isListening ? .red : accent, listening: speech.isListening, thinking: brain.state == .thinking)
                .scaleEffect(holdActive ? 0.46 : 0.42)
                .frame(width: 62, height: 62)
                .offset(x: holdCancelArmed ? -18 : 0, y: holdLocked ? -4 : 0)
                .opacity(holdCancelArmed ? 0.45 : 1.0)
                .animation(.easeOut(duration: 0.15), value: holdActive)
                .animation(.easeOut(duration: 0.15), value: holdCancelArmed)
            if holdActive && !holdLocked {
                VStack(spacing: 4) {
                    Image(systemName: "lock.fill").font(.system(size: 14, weight: .bold))
                    Image(systemName: "chevron.up").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.9))
                .padding(.vertical, 10).padding(.horizontal, 9)
                .background(Color.white.opacity(0.12), in: Capsule())
                .overlay(Capsule().stroke(accent.opacity(0.6)))
                .offset(x: 6, y: max(-86, min(-46, -46 + holdDrag.height * 0.45)))
            }
        }
        .contentShape(Rectangle())
        .gesture(voiceNoteGesture)
    }
    private var voiceNoteHint: String {
        if holdLocked { return "Tocca il microfono o l'aeroplanino per inviare" }
        if holdCancelArmed { return "Rilascia per annullare" }
        if holdActive { return "Rilascia per inviare · scorri su per bloccare" }
        return "Tocca o tieni premuto e parla"
    }
    private var voiceNoteBar: some View {
        HStack(spacing: 12) {
            Circle().fill(.red).frame(width: 11, height: 11)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text(holdElapsedText).font(.headline.monospacedDigit()).foregroundStyle(.white)
            }
            if holdLocked {
                Button {
                    endVoiceNote(send: false)
                } label: {
                    Image(systemName: "trash.fill").foregroundStyle(.red)
                        .padding(9).background(Color.white.opacity(0.10), in: Circle())
                }
                Spacer()
                Text("Vocale bloccato").font(.caption.bold()).foregroundStyle(.white.opacity(0.7))
                Spacer()
                Button {
                    endVoiceNote(send: true)
                } label: {
                    Image(systemName: "paperplane.fill").foregroundStyle(.white)
                        .padding(10).background(accent, in: Circle())
                }
            } else {
                Text(holdCancelArmed ? "Rilascia per annullare" : "Scorri per annullare")
                    .font(.subheadline).foregroundStyle(holdCancelArmed ? .red : .white.opacity(0.65))
                Image(systemName: "chevron.left").font(.caption.bold())
                    .foregroundStyle(holdCancelArmed ? .red : .white.opacity(0.65))
                    .offset(x: max(-34, min(0, holdDrag.width * 0.35)))
                Spacer()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().stroke((holdCancelArmed ? Color.red : accent).opacity(0.55)))
    }
    private var holdElapsedText: String {
        guard let holdStart else { return "0:00" }
        let seconds = max(0, Int(Date().timeIntervalSince(holdStart)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private var voiceNoteGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if pressStart == nil {
                    pressStart = Date()
                    pressOnLocked = holdLocked
                }
                if holdLocked { return }
                if !holdActive {
                    holdActive = true
                    holdCancelArmed = false
                    holdStart = Date()
                    speaker.stop()
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    speech.startHold { text in Task { await send(text) } }
                }
                holdDrag = value.translation
                let cancelNow = value.translation.width < -90
                if cancelNow != holdCancelArmed {
                    holdCancelArmed = cancelNow
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                if value.translation.height < -90 && !cancelNow {
                    holdLocked = true
                    holdActive = false
                    holdDrag = .zero
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            }
            .onEnded { value in
                let pressDuration = pressStart.map { Date().timeIntervalSince($0) } ?? 1
                let moved = max(abs(value.translation.width), abs(value.translation.height))
                pressStart = nil
                if pressOnLocked {
                    pressOnLocked = false
                    if pressDuration < 0.4 && moved < 24 {
                        endVoiceNote(send: true)
                    }
                    return
                }
                if holdLocked { return }
                // Tocco breve: inizia il vocale bloccato, mani libere.
                if pressDuration < 0.4 && moved < 24 && !holdCancelArmed {
                    holdLocked = true
                    holdActive = false
                    holdDrag = .zero
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    return
                }
                endVoiceNote(send: !holdCancelArmed)
            }
    }
    private func endVoiceNote(send shouldSend: Bool) {
        let wasRecording = holdActive || holdLocked
        holdActive = false
        holdLocked = false
        holdCancelArmed = false
        holdDrag = .zero
        holdStart = nil
        guard wasRecording else { return }
        if shouldSend {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            // Piccola attesa per l'ultima parola trascritta prima dell'invio.
            Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                speech.releaseAndSend()
            }
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            speech.cancelRecording()
        }
    }
    private var settings: some View {
        NavigationStack {
            Form {
                Section("Modalità") {
                    Toggle("Ultron: voce grave e tono tagliente", isOn: Binding(get: { ultronMode }, set: { setUltron($0) }))
                    Toggle("Idee video ofc_alev_", isOn: $videoIdeasMode)
                    Toggle("Voce risposte", isOn: $voiceEnabled)
                    Toggle("Conversazione continua mani libere", isOn: $continuousMode)
                }
                Section("ROG Ally / Comfy") {
                    TextField("Indirizzo Tailscale Ally", text: $allyAddress).keyboardType(.decimalPad)
                    Button("Apri Comfy sulla Ally") {
                        Task {
                            if let problem = await ComfyVideo.checkReachable(host: allyAddress) {
                                messages.append(.init(role: .jarvis, text: problem))
                            } else {
                                messages.append(.init(role: .jarvis, text: await DeviceTools.openVerified(appURL: comfyURL, fallbackURL: nil, label: "Comfy sulla Ally")))
                            }
                            showSettings = false
                        }
                    }
                    Text("Serve Tailscale attivo su iPhone e Ally, Comfy aperto sulla Ally.").font(.footnote)
                }
                Section("Memoria locale") {
                    if memory.items.isEmpty { Text("Nessun ricordo salvato.") }
                    ForEach(memory.items) { item in Text(item.text) }
                    Button("Dimentica tutto", role: .destructive) { memory.clear() }
                }
                Section("Pulsante Azione") {
                    Text("Impostazioni iPhone > Pulsante Azione > Scorciatoia > Parla con Jarvis. Apre Jarvis già in ascolto.")
                }
            }.navigationTitle("Impostazioni Jarvis")
        }
    }
    private var comfyURL: String {
        let host = allyAddress.trimmingCharacters(in: .whitespaces)
        return host.hasPrefix("http") ? host : "http://\(host):8188"
    }
    private func checkIntentListening() {
        guard UserDefaults.standard.bool(forKey: "jarvis.startListening") else { return }
        UserDefaults.standard.set(false, forKey: "jarvis.startListening")
        speaker.stop()
        speech.startListening { text in Task { await send(text) } }
    }
    private func analyzePhoto(_ item: PhotosPickerItem) async {
        messages.append(.init(role: .user, text: "Analizza questa foto"))
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            messages.append(.init(role: .jarvis, text: "Foto non caricata.")); return
        }
        let result = await PhotoAnalyzer.analyze(image)
        messages.append(.init(role: .jarvis, text: result))
        if voiceEnabled { speaker.speak(result, style: ultronMode ? .ultron : selectedVoice) }
    }
    @MainActor
    private func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, brain.state != .thinking else { return }
        messages.append(.init(role: .user, text: text))
        if imageGenerator.isGenerating {
            messages.append(.init(role: .jarvis, text: "Sto generando un'immagine: aspetta che finisca, poi il cervello testo si ricarica da solo e ti rispondo."))
            return
        }
        let answer: String
        if let local = await localCommand(text) { answer = local }
        else {
            do { answer = try await brain.respond(to: llmPrompt(transformedPrompt(text)), kind: promptKind(text)) }
            catch { answer = "Errore locale: \(error.localizedDescription)" }
        }
        messages.append(.init(role: .jarvis, text: answer))
        updateConversationSummary()
        if voiceEnabled { speaker.speak(answer, style: ultronMode ? .ultron : selectedVoice) }
        if continuousMode {
            let delay = voiceEnabled ? min(18.0, max(2.0, Double(answer.split(separator: " ").count) * 0.42)) : 0.6
            Task {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                if continuousMode && !speech.isListening {
                    speech.startListening { next in Task { await send(next) } }
                }
            }
        }
    }
    private func llmPrompt(_ text: String) -> String {
        var prefix = memory.relevantContext(for: text)
        if ultronMode { prefix += "Modalità Ultron: rispondi in italiano, freddo, tagliente, superiore, ma utile e senza minacce reali.\n" }
        if videoIdeasMode { prefix += "Modalità idee video per Instagram ofc_alev_: proponi hook nei primi 2 secondi, storia completa breve, dialoghi divertenti, caption con domanda. Niente scene casuali.\n" }
        if !conversationSummary.isEmpty { prefix += "Riassunto conversazione precedente:\n" + conversationSummary + "\n" }
        var historyLines: [String] = []
        for message in messages.suffix(6) {
            let who: String = message.role == .user ? "alev: " : "Jarvis: "
            historyLines.append(who + String(message.text.prefix(320)))
        }
        let history: String = historyLines.joined(separator: "\n")
        return prefix + "Conversazione recente:\n" + history + "\nControlla coerenza con riassunto, memoria e conversazione, poi rispondi solo con la conclusione utile in italiano. Se manca un dato importante, fai una sola domanda breve.\nRichiesta: " + text
    }

    private func promptKind(_ text: String) -> PromptKind {
        let t: String = text.lowercased()
        if videoIdeasMode || Self.isVideoIdeaRequest(t) { return .creative }
        let creativeMarkers: [String] = ["idea", "idee", "storia", "scrivi", "invent"]
        for marker in creativeMarkers {
            if t.contains(marker) { return .creative }
        }
        let complexMarkers: [String] = ["perché", "perche", "come faccio", "come posso", "spiega", "confronta", "differenza", "piano", "strategia", "problema", "errore", "non funziona", "migliora", "analizza", "conviene"]
        if text.count > 180 { return .complex }
        for marker in complexMarkers {
            if t.contains(marker) { return .complex }
        }
        let factualMarkers: [String] = ["quanto", "quanti", "quando", "dove", "chi è", "chi e", "cos'è", "cos e", "traduc", "riassumi"]
        for marker in factualMarkers {
            if t.contains(marker) { return .factual }
        }
        return .normal
    }
    private func updateConversationSummary() {
        // Riassunto estrattivo locale: niente secondo giro del modello, niente crash.
        // Tiene gli scambi più vecchi in forma corta, gli ultimi 6 restano interi nel prompt.
        guard messages.count > 8 else { return }
        let older = messages.dropLast(6).suffix(14)
        var lines: [String] = []
        for message in older {
            let who: String = message.role == .user ? "alev: " : "Jarvis: "
            lines.append(who + String(message.text.prefix(140)))
        }
        conversationSummary = String(lines.joined(separator: "\n").suffix(1400))
    }
    private func transformedPrompt(_ text: String) -> String {
        let t = text.lowercased()
        if t.hasPrefix("traduci") {
            return "Traduci fedelmente il testo seguente, rispondi solo con la traduzione. Se la lingua non è indicata, traduci in inglese.\n\n\(text)"
        }
        if t.contains("riassumi testo incollato") || t.contains("riassumi appunti") {
            let pasted = UIPasteboard.general.string ?? ""
            return pasted.isEmpty ? "Di' in italiano che negli appunti non c'è testo da riassumere." : "Riassumi in italiano in punti chiari e brevi:\n\n\(pasted)"
        }
        if t.hasPrefix("riassumi") {
            return "Riassumi in italiano in punti chiari e brevi il testo dopo i due punti:\n\n\(text)"
        }
        if Self.isVideoIdeaRequest(t) {
            return "Crea 3 idee video originali e complete per Instagram ofc_alev_ partendo da questa richiesta: \(text). Per ogni idea scrivi: 1) Hook primi 2 secondi: prima battuta forte + domanda a schermo. 2) Storia breve 25-40 secondi che si regge da sola, personaggi enormi in primo piano, dialoghi divertenti e volgari quanto basta, escalation assurda scena dopo scena, niente scene casuali e niente scene loop/ripetute. 3) Finale con domanda binaria per i commenti (tipo AIUTO o NON AIUTO?). 4) Caption pronta da incollare con la stessa domanda. Idee diverse tra loro, non scenette noiose."
        }
        return text
    }
    static func isVideoIdeaRequest(_ t: String) -> Bool {
        let markers = ["idee video", "idea video", "idea per un video", "idee per un video",
                       "idea per il video", "dammi un'idea", "dammi una idea", "dammi idee",
                       "un'idea per", "idea virale", "idee virali", "idea per instagram",
                       "idee per instagram", "idea per un reel", "idee reel"]
        return markers.contains { t.contains($0) }
    }
    private func durationSeconds(_ t: String) -> TimeInterval? {
        let words = t.replacingOccurrences(of: ",", with: ".").split(separator: " ")
        for (index, word) in words.enumerated() {
            guard let value = Double(word), index + 1 < words.count else { continue }
            let unit = words[index + 1]
            if unit.hasPrefix("second") { return value }
            if unit.hasPrefix("minut") { return value * 60 }
            if unit.hasPrefix("ora") || unit.hasPrefix("ore") { return value * 3600 }
        }
        return nil
    }
    private func after(_ marker: String, in text: String) -> String? {
        guard let range = text.lowercased().range(of: marker) else { return nil }
        return String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func calculate(_ text: String) -> String? {
        // Strumento deterministico: i conti li fa il codice, non il modello.
        var expr = text.lowercased()
        for marker in ["calcola", "quanto fa", "quant'è", "quante"] { expr = expr.replacingOccurrences(of: marker, with: " ") }
        expr = expr.replacingOccurrences(of: ",", with: ".")
        expr = expr.replacingOccurrences(of: "x", with: "*")
        expr = expr.replacingOccurrences(of: "×", with: "*")
        expr = expr.replacingOccurrences(of: "÷", with: "/")
        expr = expr.replacingOccurrences(of: ":", with: "/")
        // Percentuale: "20% di 150" -> 20/100*150
        if expr.contains("%") {
            expr = expr.replacingOccurrences(of: "% di ", with: "/100*")
            expr = expr.replacingOccurrences(of: "%", with: "/100")
        }
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/() ")
        let compact = expr.replacingOccurrences(of: " ", with: "")
        guard !compact.isEmpty,
              expr.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        // Validazione prima di NSExpression: parentesi bilanciate, niente
        // operatori doppi o finali, altrimenti l'espressione può far chiudere l'app.
        var depth = 0
        var previousWasOperator = true
        for ch in compact {
            if ch == "(" { depth += 1; previousWasOperator = true; continue }
            if ch == ")" {
                depth -= 1
                if depth < 0 || previousWasOperator { return nil }
                previousWasOperator = false
                continue
            }
            if "+-*/".contains(ch) {
                if previousWasOperator && ch != "-" { return nil }
                previousWasOperator = true
                continue
            }
            previousWasOperator = false
        }
        guard depth == 0, !previousWasOperator else { return nil }
        // Numeri come decimali: 7/2 deve fare 3,5, non 3.
        expr = compact.replacingOccurrences(of: "(?<![0-9.])([0-9]+)(?![0-9.])", with: "$1.0", options: .regularExpression)
        let value = NSExpression(format: expr).expressionValue(with: nil, context: nil) as? NSNumber
        guard let number = value?.doubleValue, number.isFinite else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.maximumFractionDigits = 4
        formatter.minimumFractionDigits = 0
        let shown = formatter.string(from: NSNumber(value: number)) ?? String(number)
        return "Fa \(shown)."
    }
    private func localCommand(_ text: String) async -> String? {
        let t = text.lowercased()
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "it_IT")
        if t == "stop" || t == "fermati" { continuousMode = false; speech.cancel(); speaker.stop(); return "Mani libere fermato." }
        if t == "briefing" {
            formatter.dateFormat = "HH:mm"
            return "Briefing alev: sono le \(formatter.string(from: Date())). \(DeviceTools.battery()) Memoria: \(memory.items.count) ricordi. Ally/Comfy pronta per video se Tailscale è attivo. Dimmi: idee video, genera video, calendario o promemoria."
        }
        if t == "aiuto" || t.contains("cosa puoi fare") {
            return "Comandi: ricorda che…, cosa ricordi, dimentica…, promemoria tra 10 minuti…, timer 5 minuti, calendario, cerca contatto Mario, torcia accendi/spegni, batteria, copia risposta, apri YouTube/Instagram/Google/WhatsApp/Comfy, genera video [descrizione], traduci in inglese: …, riassumi testo incollato, dammi un'idea per un video, modalità Ultron, modalità Jarvis."
        }
        if t.contains("modalità ultron") || t.contains("modalita ultron") {
            ultronMode = true
            return "ULTRON attivo. \(speaker.voiceDescription(for: .ultron)). Tono freddo. Parla, umano."
        }
        if t.contains("modalità jarvis") || t.contains("modalita jarvis") {
            ultronMode = false
            return "Modalità Jarvis ripristinata. \(speaker.voiceDescription(for: selectedVoice))."
        }
        if t.contains("modalità idee video") || t.contains("modalita idee video") { videoIdeasMode = true; return "Modalità idee video ofc_alev_ attiva. Dimmi tema o riferimento." }
        if t.hasPrefix("ricorda che ") || t.hasPrefix("ricorda ") {
            let value = after(t.hasPrefix("ricorda che ") ? "ricorda che " : "ricorda ", in: text) ?? ""
            guard !value.isEmpty else { return "Cosa devo ricordare?" }
            memory.add(value); return "Ricordato sul telefono: \(value)"
        }
        if t.contains("cosa ricordi") || t == "memoria" { return memory.summary }
        if t.hasPrefix("dimentica ") {
            let value = after("dimentica ", in: text) ?? ""
            if value.lowercased() == "tutto" { memory.clear(); return "Memoria cancellata." }
            let count = memory.forget(matching: value)
            return count == 0 ? "Non ho trovato quel ricordo." : "Dimenticati \(count) ricordi."
        }
        if t.hasPrefix("calcola ") || t.hasPrefix("quanto fa ") || t.hasPrefix("quant'è ") || (t.hasPrefix("quante ") && t.contains("%")) {
            if let result = Self.calculate(text) { return result }
        }
        if t.contains("timer") {
            guard let seconds = durationSeconds(t) else { return "Dimmi durata: timer 5 minuti." }
            return await reminders.schedule(title: "Timer Jarvis finito", seconds: seconds, isTimer: true)
        }
        if t.contains("promemoria") || t.hasPrefix("ricordami") {
            guard let seconds = durationSeconds(t) else { return "Dimmi quando: promemoria tra 10 minuti chiama Mario." }
            var title = text
            for marker in ["promemoria", "ricordami", "tra"] {
                if let value = after(marker, in: title) { title = value }
            }
            // Rimuove durata iniziale tipo "10 minuti"
            let parts = title.split(separator: " ", maxSplits: 2).map(String.init)
            if parts.count == 3, Double(parts[0]) != nil { title = parts[2] }
            return await reminders.schedule(title: title.isEmpty ? "Promemoria" : title, seconds: seconds, isTimer: false)
        }
        if t.contains("calendario") || t.contains("prossimi eventi") || t.contains("impegni") { return await calendarContacts.upcomingEvents() }
        if t.hasPrefix("cerca contatto ") || t.hasPrefix("contatto ") {
            let name = after(t.hasPrefix("cerca contatto ") ? "cerca contatto " : "contatto ", in: text) ?? ""
            return await calendarContacts.searchContact(name)
        }
        if t.contains("torcia") { return DeviceTools.setTorch(on: !t.contains("spegni")) }
        if t.contains("batteria") { return DeviceTools.battery() }
        if t.contains("copia") && t.contains("risposta") {
            guard let last = messages.last(where: { $0.role == .jarvis }) else { return "Nessuna risposta da copiare." }
            UIPasteboard.general.string = last.text; return "Ultima risposta copiata."
        }
        if t.hasPrefix("genera immagine ") || t.hasPrefix("crea immagine ") || t.hasPrefix("disegna ") {
            let prefix = t.hasPrefix("genera immagine ") ? 16 : (t.hasPrefix("crea immagine ") ? 14 : 8)
            let prompt = String(text.dropFirst(prefix)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return "Dimmi cosa devo disegnare." }
            brain.unloadForImageGeneration()
            imageGenerator.useBuiltinModel(selectedBuiltinImageModel)
            if let selected = modelImport.selectedImageModel {
                imageGenerator.useCustomModel(directory: modelImport.directory(for: selected), name: selected)
            } else {
                imageGenerator.useCustomModel(directory: nil, name: nil)
            }
            let imageResult = await imageGenerator.generate(prompt: prompt)
            // Il cervello testo si ricarica da solo subito dopo: la prossima
            // domanda deve funzionare senza crash né blocchi silenziosi.
            if let reloadError = await brain.reloadAfterImageGeneration() {
                return imageResult + "\n\n" + reloadError
            }
            return imageResult + "\nCervello testo ricaricato: chiedimi pure altro."
        }
        if t.hasPrefix("genera video ") || t.hasPrefix("crea video ") {
            let prompt = String(text.dropFirst(t.hasPrefix("genera video ") ? 13 : 11)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return "Dimmi cosa deve succedere nel video." }
            let result = await ComfyVideo.generate(prompt: prompt, host: allyAddress, model: selectedAllyVideoModel) { status in
                videoStatus = status
            }
            videoStatus = ""
            if let url = result.videoURL { lastVideoURL = url }
            return result.message
        }
        if t.hasPrefix("apri ") {
            if t.contains("youtube") { return await DeviceTools.openVerified(appURL: "youtube://", fallbackURL: "https://www.youtube.com", label: "YouTube") }
            if t.contains("instagram") { return await DeviceTools.openVerified(appURL: "instagram://app", fallbackURL: "https://www.instagram.com", label: "Instagram") }
            if t.contains("whatsapp") { return await DeviceTools.openVerified(appURL: "whatsapp://", fallbackURL: nil, label: "WhatsApp") }
            if t.contains("google") { return await DeviceTools.openVerified(appURL: "https://www.google.com", fallbackURL: nil, label: "Google") }
            if t.contains("comfy") || t.contains("ally") {
                if let problem = await ComfyVideo.checkReachable(host: allyAddress) { return problem }
                return await DeviceTools.openVerified(appURL: comfyURL, fallbackURL: nil, label: "Comfy sulla Ally")
            }
            if t.contains("impostazioni") { return await DeviceTools.openVerified(appURL: UIApplication.openSettingsURLString, fallbackURL: nil, label: "Impostazioni") }
        }
        if t.contains("che ore") || t.contains("l'ora") { formatter.dateFormat = "HH:mm"; return "Sono le \(formatter.string(from: Date()))." }
        if t.contains("che giorno") || t.contains("data di oggi") { formatter.dateStyle = .full; return "Oggi è \(formatter.string(from: Date()))." }
        if t.hasPrefix("nota ") {
            let note = String(text.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard !note.isEmpty else { return "Dimmi cosa devo salvare." }
            notes.add(note); return "Nota salvata sul telefono."
        }
        if t.contains("leggi le note") || t == "note" { return notes.notes.isEmpty ? "Non hai note salvate." : notes.notes.map { "• \($0.text)" }.joined(separator: "\n") }
        if t.contains("cancella le note") { notes.clear(); return "Note cancellate." }
        return nil
    }
}

struct HologramCore: View {
    let accent: Color
    let listening: Bool
    let thinking: Bool
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let speed = listening ? 2.4 : (thinking ? 1.6 : 0.55)
            ZStack {
                Circle().fill(RadialGradient(colors: [accent.opacity(0.62), accent.opacity(0.16), .clear], center: .center, startRadius: 3, endRadius: 68))
                ForEach(0..<4, id: \.self) { i in
                    Circle().trim(from: 0, to: [0.72, 0.48, 0.84, 0.36][i])
                        .stroke(accent.opacity(0.98 - Double(i) * 0.16), style: StrokeStyle(lineWidth: i == 0 ? 3.5 : 1.8, lineCap: .round, dash: i == 2 ? [3, 6] : []))
                        .frame(width: 82 + CGFloat(i * 20), height: 82 + CGFloat(i * 20))
                        .rotationEffect(.degrees(t * speed * (i % 2 == 0 ? 34 : -26) + Double(i * 47)))
                        .shadow(color: accent.opacity(0.55), radius: 5)
                }
                ForEach(0..<18, id: \.self) { i in
                    let angle = t * speed * 0.7 + Double(i) * .pi * 2 / 18
                    Circle().fill(accent).frame(width: i % 3 == 0 ? 4 : 2.5, height: i % 3 == 0 ? 4 : 2.5)
                        .offset(x: cos(angle) * 60, y: sin(angle) * 60).opacity(0.45 + 0.5 * abs(sin(t * 2 + Double(i))))
                }
                Circle().fill(accent.opacity(0.34)).frame(width: 54, height: 54).blur(radius: 2)
                    .scaleEffect(1 + 0.09 * sin(t * (listening ? 7 : 2.2)))
                Circle().stroke(.white.opacity(0.22), lineWidth: 1).frame(width: 58, height: 58)
                Image(systemName: listening ? "stop.fill" : "mic.fill").font(.system(size: 31, weight: .bold)).foregroundStyle(.white)
                    .shadow(color: accent, radius: 10)
            }.frame(width: 148, height: 148)
        }
    }
}
