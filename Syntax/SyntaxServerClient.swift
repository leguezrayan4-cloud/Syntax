import Foundation

enum SyntaxServerError: LocalizedError {
    case notConfigured
    case badURL
    case unauthorized
    case quotaExceeded(Quota)
    case server(Int, String)
    case network(Error)
    case decoding

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "L'application n'est pas configurée."
        case .badURL:
            return "Adresse de serveur invalide."
        case .unauthorized:
            return "Clé de serveur refusée. Vérifie SYNTAX_API_KEY sur le PC."
        case .quotaExceeded(let quota):
            return "Quota journalier atteint (\(quota.used)/\(quota.limit)). Réessaie demain."
        case .server(let code, let message):
            return "Le serveur a répondu \(code) : \(message)"
        case .network:
            return "Le serveur est injoignable. Vérifie que le PC et Ollama sont allumés et sur le même réseau (ou le tunnel distant)."
        case .decoding:
            return "Réponse du serveur illisible."
        }
    }
}

struct Quota: Codable {
    let tier: String?
    let used: Int
    let limit: Int
    let remaining: Int
    let resetsAt: String
}

struct ChatAPIResponse: Decodable {
    let message: APIMessage
    let quota: Quota?
}

/// Parle exclusivement à Syntax Server (jamais directement à Ollama).
/// Le serveur est seul responsable de forcer le modèle, d'appliquer les
/// quotas et de parler à Ollama en local.
struct SyntaxServerClient {
    let baseURL: String
    let apiKey: String
    let deviceID: String
    let modelTier: AIModel

    func request(path: String, method: String) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw SyntaxServerError.notConfigured }
        guard let url = URL(string: baseURL + path) else { throw SyntaxServerError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = AppConfig.serverTimeout
        req.setValue(apiKey, forHTTPHeaderField: "X-Syntax-Key")
        req.setValue(deviceID, forHTTPHeaderField: "X-Syntax-Device")
        req.setValue(modelTier.headerValue, forHTTPHeaderField: "X-Syntax-Model")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
        return req
    }

    func send(_ req: URLRequest) async throws -> Data {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw SyntaxServerError.network(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw SyntaxServerError.unauthorized }
        if status == 429 {
            if let quota = try? SyntaxJSON.decoder.decode(QuotaEnvelope.self, from: data).quota {
                throw SyntaxServerError.quotaExceeded(quota)
            }
            throw SyntaxServerError.server(429, "Quota atteint.")
        }
        guard (200...299).contains(status) else {
            let message = (try? SyntaxJSON.decoder.decode(ErrorEnvelope.self, from: data).error) ?? "Erreur inconnue."
            throw SyntaxServerError.server(status, message)
        }
        return data
    }

    func chat(_ messages: [APIMessage], tools: [ToolSpec]) async throws -> (APIMessage, Quota?) {
        var req = try request(path: "/api/chat", method: "POST")
        req.httpBody = try SyntaxJSON.encoder.encode(ChatRequest(model: modelTier.ollamaName, messages: messages, tools: tools, stream: false))
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(ChatAPIResponse.self, from: data) else { throw SyntaxServerError.decoding }
        return (decoded.message, decoded.quota)
    }

    func quota() async throws -> Quota {
        let req = try request(path: "/api/quota", method: "GET")
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(Quota.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded
    }

    /// Demande au serveur un titre court généré par l'IA à partir des
    /// premiers échanges de la conversation.
    func generateTitle(messages: [APIMessage]) async throws -> String {
        var req = try request(path: "/api/title", method: "POST")
        req.httpBody = try SyntaxJSON.encoder.encode(TitleRequest(messages: messages))
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(TitleResponse.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded.title
    }

    func fetchConversations() async throws -> [Conversation] {
        let req = try request(path: "/api/conversations", method: "GET")
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(ConversationsEnvelope.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded.conversations
    }

    @discardableResult
    func pushConversations(_ conversations: [Conversation]) async throws -> [Conversation] {
        var req = try request(path: "/api/conversations", method: "PUT")
        req.httpBody = try SyntaxJSON.encoder.encode(ConversationsEnvelope(conversations: conversations))
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(ConversationsEnvelope.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded.conversations
    }

    /// URL des évènements temps réel (Server-Sent Events). L'authentification
    /// par en-tête n'est pas disponible pour EventSource côté natif, donc on
    /// se connecte avec URLSession en flux et on ajoute l'en-tête manuellement.
    func eventsRequest() throws -> URLRequest {
        try request(path: "/api/events", method: "GET")
    }

    /// Crée une génération côté serveur.
    func createGeneration(requestId: String, conversationId: String, messages: [APIMessage]) async throws -> GenerationSnapshot {
        var req = try request(path: "/api/generations", method: "POST")
        let body = GenerationCreateRequest(requestId: requestId, conversationId: conversationId, messages: messages)
        req.httpBody = try SyntaxJSON.encoder.encode(body)
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(GenerationSnapshot.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded
    }

    /// Liste des générations d'une conversation.
    func generations(conversationId: String) async throws -> [GenerationSnapshot] {
        var req = try request(path: "/api/generations?conversation=\(conversationId)", method: "GET")
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(GenerationList.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded.list
    }

    /// Récupère une génération par son id.
    func generation(id: String) async throws -> GenerationSnapshot? {
        var req = try request(path: "/api/generations/\(id)", method: "GET")
        let data = try await send(req)
        return try? SyntaxJSON.decoder.decode(GenerationSnapshot.self, from: data)
    }

    /// Annule une génération.
    func cancelGeneration(id: String) async throws -> Bool {
        var req = try request(path: "/api/generations/\(id)/cancel", method: "POST")
        let data = try await send(req)
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    /// Pousse les projets vers le serveur (mock local, Firebase plus tard).
    func pushProjects(_ projects: [Project]) async throws -> [Project] {
        var req = try request(path: "/api/projects", method: "PUT")
        req.httpBody = try SyntaxJSON.encoder.encode(ProjectsEnvelope(projects: projects))
        let data = try await send(req)
        guard let decoded = try? SyntaxJSON.decoder.decode(ProjectsEnvelope.self, from: data) else { throw SyntaxServerError.decoding }
        return decoded.projects
    }
}

private struct QuotaEnvelope: Decodable { let quota: Quota }
private struct ErrorEnvelope: Decodable { let error: String }
private struct ConversationsEnvelope: Codable { var conversations: [Conversation] }
private struct TitleRequest: Encodable { let messages: [APIMessage] }
private struct TitleResponse: Decodable { let title: String }

// Générations
private struct GenerationSnapshot: Codable {
    let id: String
    let status: String
    let text: String?
    let error: String?
    let createdAt: String?
    let quota: Quota?
}
private struct GenerationList: Codable { let list: [GenerationSnapshot] }
private struct GenerationCreateRequest: Encodable {
    let requestId: String
    let conversationId: String
    let messages: [APIMessage]
}

// Projets
private struct ProjectsEnvelope: Codable { var projects: [Project] }
