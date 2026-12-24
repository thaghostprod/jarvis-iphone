import Combine
import Foundation

struct MemoryItem: Identifiable, Codable {
    let id: UUID
    let text: String
    let createdAt: Date
}

@MainActor
final class MemoryStore: ObservableObject {
    @Published private(set) var items: [MemoryItem] = []
    private let key = "jarvis.memory.v1"
    init() { load() }
    func add(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        items.append(MemoryItem(id: UUID(), text: clean, createdAt: Date())); save()
    }
    func forget(matching query: String) -> Int {
        let q = query.lowercased()
        let before = items.count
        items.removeAll { $0.text.lowercased().contains(q) }
        save(); return before - items.count
    }
    func clear() { items = []; save() }
    var summary: String {
        items.isEmpty ? "Non ricordo ancora niente." : items.map { "• \($0.text)" }.joined(separator: "\n")
    }
    var promptContext: String {
        items.isEmpty ? "" : "Memoria locale di alev:\n" + items.suffix(30).map { "- \($0.text)" }.joined(separator: "\n") + "\n"
    }
    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([MemoryItem].self, from: data) else { return }
        items = decoded
    }
    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}
