import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct Quota: Decodable { let daily: Int; let used: Int; let left: Int }
struct MeInfo: Decodable { let kind: String; let username: String?; let tier: String; let label: String; let quota: Quota }
struct AuthUser: Decodable { let username: String; let tier: String }
struct AuthReply: Decodable { let token: String; let user: AuthUser }
struct OKReply: Decodable { let ok: Bool }
struct ServerConversation: Decodable, Identifiable { let id: String; let title: String; let pinned: Bool }
struct ConversationList: Decodable { let conversations: [ServerConversation] }
struct ServerMessage: Decodable { let role: String; let content: String; let reasoning: String? }
struct ServerConversationDetail: Decodable { let id: String; let title: String?; let messages: [ServerMessage] }
struct PatchReply: Decodable { let id: String; let title: String; let pinned: Bool }
struct MemoryNote: Decodable, Identifiable { let id: String; let text: String }
struct NotesReply: Decodable { let notes: [MemoryNote] }

enum API {
    /// Prépare une requête : clé de l'app, plus compte (jeton) ou invité (identifiant d'appareil).
    static func request(_ method: String, _ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 30) throws -> URLRequest {
        var req = URLRequest(url: Config.serverURL.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(Config.apiKey, forHTTPHeaderField: "X-Syntax-Key")
        req.setValue("true", forHTTPHeaderField: "ngrok-skip-browser-warning")
        if let token = Session.token {
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        } else {
            req.setValue(Session.guestID, forHTTPHeaderField: "X-Syntax-Guest")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    static func send<T: Decodable>(_ type: T.Type, _ method: String, _ path: String, body: [String: Any]? = nil) async throws -> T {
        let req = try request(method, path, body: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError(message: errorMessage(data, code))
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func errorMessage(_ data: Data, _ code: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let e = obj["error"] as? String { return e }
        return "Erreur serveur (\(code))."
    }
}
