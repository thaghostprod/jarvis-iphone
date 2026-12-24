import Combine
import Foundation

@MainActor
final class NotesStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    private let key = "jarvis.note.v1"
    init() { load() }
    func add(_ text: String) {
        notes.append(Note(id: UUID(), text: text, createdAt: Date())); save()
    }
    func clear() { notes = []; save() }
    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Note].self, from: data) else { return }
        notes = decoded
    }
    private func save() {
        if let data = try? JSONEncoder().encode(notes) { UserDefaults.standard.set(data, forKey: key) }
    }
}
