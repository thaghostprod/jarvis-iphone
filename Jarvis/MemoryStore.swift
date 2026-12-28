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
        items.removeAll { $0.text.lowercased() == clean.lowercased() }
        items.append(MemoryItem(id: UUID(), text: clean, createdAt: Date()))
        if items.count > 200 { items.removeFirst(items.count - 200) }
        save()
    }
    func relevantContext(for query: String) -> String {
        guard !items.isEmpty else { return "" }
        let stop: Set<String> = ["come", "cosa", "questo", "questa", "quello", "della", "delle", "degli", "sono", "vorrei", "puoi", "fai", "dimmi", "jarvis", "alev"]
        let words = Set(query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 3 && !stop.contains($0) })
        let scored = items.enumerated().map { index, item -> (score: Double, index: Int, item: MemoryItem) in
            let text = item.text.lowercased()
            var score = 0.0
            for word in words {
                if text.contains(word) { score += 2 }
                else if word.count > 5 && text.contains(String(word.prefix(5))) { score += 1 }
            }
            // Recenza leggera: a pari rilevanza vince il ricordo più nuovo.
            score += Double(index) / Double(max(items.count, 1)) * 0.5
            return (score, index, item)
        }
        let relevant = scored.filter { $0.score >= 2 }.sorted { ($0.score, $0.index) > ($1.score, $1.index) }.prefix(8).map(\.item)
        let chosen = relevant.isEmpty ? Array(items.suffix(6)) : relevant
        return "Memoria locale pertinente di alev:\n" + chosen.map { "- \(String($0.text.prefix(240)))" }.joined(separator: "\n") + "\nUsa la memoria solo se pertinente, non ripeterla senza motivo.\n"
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
