import Foundation

enum OllamaError: LocalizedError {
    case badURL
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Adresse Ollama invalide."
        case .http(let code): return "Ollama a répondu \(code)."
        }
    }
}

// Appelle Ollama sur ton PC (adresse réglable dans l'app)
struct OllamaClient {
    let baseURL: String
    let model: String

    func chat(_ messages: [APIMessage], tools: [ToolSpec]) async throws -> APIMessage {
        guard let url = URL(string: baseURL + "/api/chat") else { throw OllamaError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("true", forHTTPHeaderField: "ngrok-skip-browser-warning")
        req.httpBody = try JSONEncoder().encode(
            ChatRequest(model: model, messages: messages, tools: tools, stream: false)
        )

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw OllamaError.http(status) }
        return try JSONDecoder().decode(ChatResponse.self, from: data).message
    }
}
