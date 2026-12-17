import Foundation

// Modèles renvoyés par les routes /api/generations de Syntax Server.

struct GenerationSnapshot: Decodable {
    let id: String
    let status: String          // queued, running, done, cancelled, failed, interrupted
    let text: String
    let error: String?
    let lastSeq: Int
    let quota: Quota?
    let createdAt: String?
    let conversationId: String?
}

struct GenerationEventData: Decodable {
    let text: String?           // token
    let label: String?          // activity
    let step: String?           // activity (catégorie : think, vision, tool…)
    let detail: String?         // activity : sous-ligne lisible (requête, lieu…)
    let icon: String?           // activity : symbole SF de la sous-ligne
    let message: String?        // error, interrupted
}

struct GenerationEvent: Decodable {
    let seq: Int
    let type: String
    let data: GenerationEventData?
}

struct GenerationEventsPage: Decodable {
    let id: String
    let status: String
    let lastSeq: Int
    let events: [GenerationEvent]
}

private struct GenerationList: Decodable {
    let list: [GenerationSnapshot]
}

// Message programmé côté serveur (envoyé à une date/heure ou après la réponse en cours).
struct ScheduledMessage: Decodable, Identifiable, Equatable {
    let id: String
    let conversationId: String
    let text: String
    let mode: String            // "at" (date/heure) ou "after" (après la réponse en cours)
    let sendAt: String?
    let status: String          // pending, running, sent, failed, cancelled
    let error: String?
    let generationId: String?
    let createdAt: String?
    let updatedAt: String?
    let sentAt: String?

    var isActive: Bool { status == "pending" || status == "running" }
}

private struct ScheduledList: Decodable {
    let items: [ScheduledMessage]
}

private struct ScheduledEnvelope: Decodable {
    let item: ScheduledMessage
}

private struct CreateScheduledBody: Encodable {
    let conversationId: String
    let text: String
    let mode: String
    let sendAt: String?
    let model: String?
    let memory_scope: String?
    let emoji_level: Int?
}

/// Conversion des dates des messages programmés (ISO 8601, avec ou sans millisecondes).
enum ScheduledDate {
    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func date(from raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}

private struct CreateGenerationBody: Encodable {
    let requestId: String
    let conversationId: String
    let messages: [APIMessage]
    /// Modèle Ollama choisi par l'utilisateur ; absent = modèle par défaut du serveur.
    let model: String?
    /// « chat » : mémoire propre à la conversation ; « global » : mémoire partagée par le compte.
    let memory_scope: String?
    /// Niveau d'emojis demandé (0 = aucun, 100 = beaucoup).
    let emoji_level: Int?
}

// Toutes les requêtes passent par SyntaxServerClient (clé, appareil, quotas inclus).
extension SyntaxServerClient {

    /// Crée une génération côté serveur. Le serveur continue même si l'app se ferme.
    func createGeneration(requestId: String, conversationId: String, messages: [APIMessage]) async throws -> GenerationSnapshot {
        var req = try request(path: "/api/generations", method: "POST")
        req.httpBody = try SyntaxJSON.encoder.encode(
            CreateGenerationBody(requestId: requestId, conversationId: conversationId, messages: messages, model: ChosenModel.current, memory_scope: UserDefaults.standard.string(forKey: AppSettings.memoryScopeKey), emoji_level: AppSettings.emojiLevelForRequest)
        )
        return try decodeGeneration(GenerationSnapshot.self, from: try await send(req))
    }

    func generation(id: String) async throws -> GenerationSnapshot {
        let req = try request(path: "/api/generations/\(id)", method: "GET")
        return try decodeGeneration(GenerationSnapshot.self, from: try await send(req))
    }

    /// Événements à partir du curseur `after` (le dernier numéro déjà reçu).
    func events(id: String, after: Int) async throws -> GenerationEventsPage {
        let req = try request(path: "/api/generations/\(id)/events?after=\(after)", method: "GET")
        return try decodeGeneration(GenerationEventsPage.self, from: try await send(req))
    }

    func cancelGeneration(id: String) async throws -> GenerationSnapshot {
        let req = try request(path: "/api/generations/\(id)/cancel", method: "POST")
        return try decodeGeneration(GenerationSnapshot.self, from: try await send(req))
    }

    /// Générations d'une conversation (utilisé pour reprendre une génération en cours).
    func generations(conversationId: String) async throws -> [GenerationSnapshot] {
        let encoded = conversationId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let req = try request(path: "/api/generations?conversation=\(encoded)", method: "GET")
        return try decodeGeneration(GenerationList.self, from: try await send(req)).list
    }

    /// Messages programmés de l'utilisateur (toutes conversations).
    func scheduledMessages() async throws -> [ScheduledMessage] {
        let req = try request(path: "/api/scheduled", method: "GET")
        return try decodeGeneration(ScheduledList.self, from: try await send(req)).items
    }

    /// Programme un message : `mode = "at"` avec `sendAt`, ou `"after"` pour
    /// juste après la fin de la réponse en cours.
    func scheduleMessage(conversationId: String, text: String, mode: String, sendAt: Date?) async throws -> ScheduledMessage {
        var req = try request(path: "/api/scheduled", method: "POST")
        let body = CreateScheduledBody(
            conversationId: conversationId,
            text: text,
            mode: mode,
            sendAt: sendAt.map { ScheduledDate.string(from: $0) },
            model: ChosenModel.current,
            memory_scope: UserDefaults.standard.string(forKey: AppSettings.memoryScopeKey),
            emoji_level: AppSettings.emojiLevelForRequest
        )
        req.httpBody = try SyntaxJSON.encoder.encode(body)
        return try decodeGeneration(ScheduledEnvelope.self, from: try await send(req)).item
    }

    /// Annule un message programmé encore en attente.
    func cancelScheduled(id: String) async throws -> ScheduledMessage {
        let req = try request(path: "/api/scheduled/\(id)", method: "DELETE")
        return try decodeGeneration(ScheduledEnvelope.self, from: try await send(req)).item
    }

    private func decodeGeneration<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? SyntaxJSON.decoder.decode(T.self, from: data) else {
            throw SyntaxServerError.decoding
        }
        return value
    }
}
