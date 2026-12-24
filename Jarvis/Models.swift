import Foundation

struct ChatMessage: Identifiable {
    let id = UUID()
    let role: Role
    var text: String
    enum Role { case user, jarvis }
}

struct Note: Identifiable, Codable {
    let id: UUID
    let text: String
    let createdAt: Date
}
