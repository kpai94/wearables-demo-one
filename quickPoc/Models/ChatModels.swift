import Foundation

enum ChatRole: String, Codable {
    case user
    case assistant
    case system
}

struct ChatMessage: Identifiable, Codable {
    let id: UUID
    let role: ChatRole
    let text: String
    let product: Product?
    /// Optional photo (typically JPEG bytes) to render as an image bubble.
    let imageData: Data?
    /// Optional internal explanation of why a match was selected.
    let reasoning: String?

    init(
        id: UUID = UUID(),
        role: ChatRole,
        text: String,
        product: Product? = nil,
        imageData: Data? = nil,
        reasoning: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.product = product
        self.imageData = imageData
        self.reasoning = reasoning
    }
}
