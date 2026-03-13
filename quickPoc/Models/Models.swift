import Foundation

/// Flexible product model (catalogs vary by product type).
struct Product: Codable, Identifiable {
    /// Use SKU as stable identifier across systems.
    var id: String { sku }

    let name: String
    let sku: String

    // Common optional metadata
    let price: Double?
    let description: String?
    let material: String?
    let inStock: Bool?

    // Apparel-specific
    let sizes: [String]?
    let colors: [String]?
    let recommendations: [String]?

    // General product metadata (e.g., wellness items)
    let brand: String?
    let category: String?
    let form: String?
    let size: String?
    let activeIngredients: String?

    /// Offer snippets like "10% off this week" (used for optional audio alerts).
    let offers: [String]?
}

/// The response structure from your RAG service.
struct RAGSearchResponse: Codable {
    let success: Bool
    let product: Product?
    let reasoning: String
    let message: String?
    /// Optional short, spoken-friendly offer line generated server-side.
    let spokenOffer: String?
}
