import AppIntents
import Foundation

struct OpenJarvisListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Parla con Jarvis"
    static var description = IntentDescription("Apre Jarvis e avvia subito l'ascolto vocale italiano.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "jarvis.startListening")
        return .result()
    }
}

struct JarvisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenJarvisListeningIntent(),
            phrases: ["Parla con \(.applicationName)", "Apri \(.applicationName) in ascolto"],
            shortTitle: "Parla con Jarvis",
            systemImageName: "mic.fill"
        )
    }
}
