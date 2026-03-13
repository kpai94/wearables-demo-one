import Foundation

/// Minimal HTTP client for the local `vectorDB` FastAPI service.
/// (Not used by default in the POC; kept for later.)
final class RAGAPIClient {
    struct Config {
        /// Set via Info.plist if desired:
        /// `PUREGREENS_RAG_BASE_URL` -> e.g. `http://192.168.1.50:8000`
        static var baseURL: URL = {
            if let s = Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_RAG_BASE_URL") as? String,
               let url = URL(string: s) {
                return url
            }
            return URL(string: "http://localhost:8000")!
        }()

        /// POC-only: API key to call your hosted RAG service.
        /// Store in Info.plist as `PUREGREENS_RAG_API_KEY`.
        /// NOTE: anything shipped in an app can be extracted; for production use a stronger auth model.
        static var apiKey: String? = {
            (Bundle.main.object(forInfoDictionaryKey: "PUREGREENS_RAG_API_KEY") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }()
    }

    private struct ImageRequest: Codable { let image_base64: String }
    private struct TextRequest: Codable { let query: String; let k: Int }

    func searchProduct(imageData: Data) async throws -> RAGSearchResponse {
        let base64 = imageData.base64EncodedString()
        let body = try JSONEncoder().encode(ImageRequest(image_base64: base64))
        let url = Config.baseURL.appendingPathComponent("search-product")
        return try await post(url: url, body: body)
    }

    func searchText(_ query: String, k: Int = 1) async throws -> RAGSearchResponse {
        let body = try JSONEncoder().encode(TextRequest(query: query, k: k))
        let url = Config.baseURL.appendingPathComponent("search-text")
        return try await post(url: url, body: body)
    }

    private func post(url: URL, body: Data) async throws -> RAGSearchResponse {
        let start = CFAbsoluteTimeGetCurrent()
        AppLogger.rag("POST \(url.absoluteString) (bytes=\(body.count))")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = Config.apiKey, !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        if let http = response as? HTTPURLResponse {
            AppLogger.rag("← HTTP \(http.statusCode) \(url.lastPathComponent) (ms=\(elapsedMs), bytes=\(data.count))")
        } else {
            AppLogger.rag("← response \(url.lastPathComponent) (ms=\(elapsedMs), bytes=\(data.count))")
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let payload = String(data: data, encoding: .utf8) ?? "<non-text response>"
            throw NSError(
                domain: "PureGreens.RAGAPIClient",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(payload)"]
            )
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(RAGSearchResponse.self, from: data)
    }
}
