import SwiftUI

struct ContentView: View {
    @StateObject private var brain = JarvisBrain()
    @StateObject private var speech = SpeechRecognizer()
    @StateObject private var speaker = Speaker()
    @StateObject private var notes = NotesStore()
    @State private var messages: [ChatMessage] = [.init(role: .jarvis, text: "Ciao alev. Jarvis locale pronto. Tocca il microfono e parla, oppure scrivi.")]
    @State private var input = ""
    @State private var voiceEnabled = true
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.01, green: 0.03, blue: 0.08), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                header
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(messages) { message in bubble(message).id(message.id) }
                            if speech.isListening && !speech.transcript.isEmpty {
                                bubble(.init(role: .user, text: speech.transcript))
                            }
                        }.padding(.horizontal)
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                if let error = speech.errorMessage { Text(error).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                microphoneButton
                inputBar
            }.padding(.vertical, 10)
        }
        .preferredColorScheme(.dark)
        .task { await brain.prepare() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("JARVIS").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.cyan)
                Text(statusText).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            Toggle("Voce", isOn: $voiceEnabled).labelsHidden().tint(.cyan)
            Image(systemName: voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill").foregroundStyle(.cyan)
        }.padding(.horizontal)
    }

    private var statusText: String {
        switch brain.state {
        case .idle: return "Locale · modello da caricare"
        case .loading: return "Scarico/carico Qwen3 1.7B locale…"
        case .ready: return "Locale · Qwen3 1.7B · italiano"
        case .thinking: return "Sto pensando in locale…"
        case .failed(let message): return message
        }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 42) }
            Text(message.text)
                .foregroundStyle(.white)
                .padding(12)
                .background(message.role == .user ? Color.cyan.opacity(0.28) : Color.white.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.cyan.opacity(0.35)))
            if message.role == .jarvis { Spacer(minLength: 42) }
        }
    }

    private var microphoneButton: some View {
        VStack(spacing: 7) {
            Button {
                speaker.stop()
                speech.toggle { text in Task { await send(text) } }
            } label: {
                ZStack {
                    Circle().fill(speech.isListening ? Color.red.opacity(0.25) : Color.cyan.opacity(0.18))
                    Circle().stroke(speech.isListening ? .red : .cyan, lineWidth: 3)
                    Image(systemName: speech.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 46, weight: .bold)).foregroundStyle(.white)
                }.frame(width: 132, height: 132)
                .shadow(color: speech.isListening ? .red.opacity(0.7) : .cyan.opacity(0.7), radius: 24)
            }
            Text(speech.isListening ? "Ti ascolto… tocca per inviare" : "Tocca e parla")
                .font(.headline).foregroundStyle(.white.opacity(0.85))
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Scrivi a Jarvis…", text: $input, axis: .vertical)
                .focused($inputFocused).lineLimit(1...4).padding(12)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(.white)
            Button {
                let text = input; input = ""; inputFocused = false
                Task { await send(text) }
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 38)).foregroundStyle(.cyan)
            }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || brain.state == .thinking)
        }.padding(.horizontal)
    }

    @MainActor
    private func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messages.append(.init(role: .user, text: text))
        let answer: String
        if let local = localCommand(text) {
            answer = local
        } else {
            do { answer = try await brain.respond(to: text) }
            catch { answer = "Errore locale: \(error.localizedDescription)" }
        }
        messages.append(.init(role: .jarvis, text: answer))
        if voiceEnabled { speaker.speak(answer) }
    }

    private func localCommand(_ text: String) -> String? {
        let t = text.lowercased()
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "it_IT")
        if t.contains("che ore") || t.contains("l'ora") {
            formatter.dateFormat = "HH:mm"; return "Sono le \(formatter.string(from: Date()))."
        }
        if t.contains("che giorno") || t.contains("data di oggi") {
            formatter.dateStyle = .full; return "Oggi è \(formatter.string(from: Date()))."
        }
        if t.hasPrefix("nota ") {
            let note = String(text.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard !note.isEmpty else { return "Dimmi cosa devo salvare." }
            notes.add(note); return "Nota salvata sul telefono."
        }
        if t.contains("leggi le note") || t == "note" {
            return notes.notes.isEmpty ? "Non hai note salvate." : notes.notes.map { "• \($0.text)" }.joined(separator: "\n")
        }
        if t.contains("cancella le note") { notes.clear(); return "Note cancellate." }
        return nil
    }
}
