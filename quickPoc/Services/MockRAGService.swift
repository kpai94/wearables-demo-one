import Foundation
import UIKit

/// Offline mock that simulates a vector DB + RAG lookup.
final class MockRAGService {
    static let shared = MockRAGService()
    private init() {}

    private enum ImageIntent {
        case generalProduct
        case vicksStockLookup
    }

    /// Tiny bit of state so the next photo can complete the scripted demo.
    private var pendingImageIntent: ImageIntent = .generalProduct

    func searchProduct(fromText query: String) async throws -> RAGSearchResponse {
        AppLogger.rag("Mock vectorDB text search: \(query)")
        try await Task.sleep(nanoseconds: 400 * NSEC_PER_MSEC)

        let q = query.lowercased()

        // --- Scripted demo conversation (assistant-only messages) ---
        if q.contains("cold") || (q.contains("otc") && (q.contains("med") || q.contains("medication"))) {
            return RAGSearchResponse(
                success: false,
                product: nil,
                reasoning: "Scripted demo: cold/OTC options.",
                message: """
I can help with that. Here are a few popular **over‑the‑counter** options people look for (quick note: not medical advice):

- **Tylenol** (acetaminophen): fever + aches
- **Ibuprofen** (Advil/Motrin): aches + inflammation
- **Crocin** (acetaminophen brand): fever + body pain

Which is bothering you most right now—**fever/aches**, **sore throat**, or **congestion**?
""",
                spokenOffer: nil
            )
        }

        if (q.contains("nasal") || q.contains("congestion")) && (q.contains("spray") || q.contains("sprays")) {
            return RAGSearchResponse(
                success: false,
                product: nil,
                reasoning: "Scripted demo: nasal spray options.",
                message: """
Yes — a few common nasal spray options you’ll usually see in-store:

- Saline spray: gentle, drug-free (great for dryness)
- Flonase (fluticasone): best when allergies are the driver
- Afrin (oxymetazoline): fast decongestant, short-term only

Is this more like allergies, dryness, or a really blocked nose?
""",
                spokenOffer: nil
            )
        }

        if q.contains("lotion") || q.contains("lotions") {
            return RAGSearchResponse(
                success: false,
                product: nil,
                reasoning: "Scripted demo: topical/lotion suggestions.",
                message: """
For a rub/lotion style topical, a super common pick is Vicks VapoRub (menthol + eucalyptus).

Would you like to know where it’s available?
""",
                spokenOffer: nil
            )
        }

        // If the user asks for stock on Vicks, prompt for a photo (demo step).
        if (q.contains("stock") || q.contains("in stock") || q.contains("available")) && (q.contains("vicks") || q.contains("vaporub")) {
            pendingImageIntent = .vicksStockLookup
            return RAGSearchResponse(
                success: false,
                product: nil,
                reasoning: "Scripted demo: request photo for stock lookup.",
                message: """
Absolutely — snap a quick photo of the front label so I can confirm the exact Vicks.

Tap the camera icon, take a picture, and I’ll tell you what it is and where it’s available.
""",
                spokenOffer: nil
            )
        }

        if q.contains("vicks") || q.contains("vaporub") || (q.contains("menthol") && q.contains("eucalyptus")) {
            let product = Product(
                name: "Vicks VapoRub",
                sku: "HLTH-VICKS-VR-001",
                price: 7.99,
                description: "Topical cough suppressant and analgesic ointment with a strong menthol/eucalyptus aroma. External use only.",
                material: nil,
                inStock: true,
                sizes: nil,
                colors: nil,
                recommendations: nil,
                brand: "Vicks",
                category: "Health & Wellness",
                form: "Ointment",
                size: "50 g",
                activeIngredients: "Camphor, Menthol, Eucalyptus Oil",
                offers: ["10% off this week"]
            )
            return RAGSearchResponse(
                success: true,
                product: product,
                reasoning: "Mock retrieval matched keywords (vicks/vaporub/menthol/eucalyptus).",
                message: nil,
                spokenOffer: nil
            )
        }

        if q.contains("linen") || q.contains("blazer") {
            let product = Product(
                name: "Premium Linen Blazer",
                sku: "APP-BLZ-001",
                price: 189.99,
                description: "Lightweight, breathable linen blazer for summer business casual.",
                material: "100% Organic Linen",
                inStock: true,
                sizes: ["S", "M", "L", "XL"],
                colors: ["Navy", "Sand", "Charcoal"],
                recommendations: ["Linen Trousers", "Silk Tie"],
                brand: "PureGreens",
                category: "Apparel",
                form: nil,
                size: nil,
                activeIngredients: nil,
                offers: ["5% off for members"]
            )
            return RAGSearchResponse(
                success: true,
                product: product,
                reasoning: "Mock retrieval matched keywords (linen/blazer).",
                message: nil,
                spokenOffer: nil
            )
        }

        return RAGSearchResponse(
            success: false,
            product: nil,
            reasoning: "Mock retrieval found no strong keyword match.",
            message: "No matching product found.",
            spokenOffer: nil
        )
    }

    func searchProduct(from imageData: Data) async throws -> RAGSearchResponse {
        AppLogger.rag("Mock image search (offline)")
        try await Task.sleep(nanoseconds: 900 * NSEC_PER_MSEC)

        let product: Product
        let reasoning: String

        if pendingImageIntent == .vicksStockLookup {
            pendingImageIntent = .generalProduct
            product = Product(
                name: "Vicks VapoRub",
                sku: "HLTH-VICKS-VR-001",
                price: 7.99,
                description: """
Topical cough suppressant and analgesic ointment with a strong menthol/eucalyptus aroma. External use only.

Availability (demo):
- Downtown store: 12
- Mission store: 4
- SoMa store: out of stock
""",
                material: nil,
                inStock: true,
                sizes: nil,
                colors: nil,
                recommendations: nil,
                brand: "Vicks",
                category: "Health & Wellness",
                form: "Ointment",
                size: "50 g",
                activeIngredients: "Camphor, Menthol, Eucalyptus Oil",
                offers: ["10% off this week"]
            )
            reasoning = "Scripted demo: photo used to identify Vicks and return demo availability."
        } else {
            // Default POC behavior (keeps existing apparel demo working).
            product = Product(
                name: "Premium Linen Blazer",
                sku: "APP-BLZ-001",
                price: 189.99,
                description: "A lightweight, breathable linen blazer perfect for summer business casual.",
                material: "100% Organic Linen",
                inStock: true,
                sizes: ["S", "M", "L", "XL"],
                colors: ["Navy", "Sand", "Charcoal"],
                recommendations: ["Linen Trousers", "Silk Tie"],
                brand: "PureGreens",
                category: "Apparel",
                form: nil,
                size: nil,
                activeIngredients: nil,
                offers: ["10% off today only"]
            )
            reasoning = "Mock visual analysis matched a linen blazer silhouette."
        }

        AppLogger.rag("Match found: \(product.name) (SKU: \(product.sku))")

        return RAGSearchResponse(
            success: true,
            product: product,
            reasoning: reasoning,
            message: nil,
            spokenOffer: nil
        )
    }
}
