import Foundation

/// Un message en attente d'envoi : il contient la requête complète (avec les
/// photos déjà encodées) pour pouvoir être rejoué à l'identique. Le
/// `requestId` est stable : le serveur ne créera jamais deux générations pour
/// le même message, même si on réessaie plusieurs fois.
struct PendingRequest: Codable, Identifiable {
    var id: String              // = requestId
    let conversationId: String
    let messages: [APIMessage]
    let createdAt: Date
    var attempts: Int
}

/// File d'attente hors-ligne persistante. Quand l'envoi échoue faute de
/// réseau, la requête est conservée sur disque et rejouée automatiquement dès
/// que la connexion revient (ou au prochain lancement de l'app).
@MainActor
final class OfflineQueue: ObservableObject {
    static let shared = OfflineQueue()

    @Published private(set) var pending: [PendingRequest] = []
    @Published private(set) var isSending = false

    private var isFlushing = false

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pending-requests.json")
    }()

    private init() {
        load()
    }

    var count: Int { pending.count }

    func enqueue(conversationId: String, requestId: String, messages: [APIMessage]) {
        guard !pending.contains(where: { $0.id == requestId }) else { return }
        pending.append(PendingRequest(
            id: requestId,
            conversationId: conversationId,
            messages: messages,
            createdAt: Date(),
            attempts: 0
        ))
        save()
    }

    /// Rejoue la file. `store` sert à enregistrer la réponse finale dans la
    /// conversation concernée. La fonction s'arrête à la première erreur
    /// réseau et reprendra plus tard.
    func flush(store: ConversationStore) async {
        guard !isFlushing, !pending.isEmpty, Connectivity.shared.isOnline else { return }
        isFlushing = true
        isSending = true
        defer {
            isFlushing = false
            isSending = false
        }

        let client = SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: AIModel(rawValue: UserDefaults.standard.string(forKey: "aiModel") ?? "") ?? .free
        )

        while let item = pending.first {
            do {
                let created = try await client.createGeneration(
                    requestId: item.id,
                    conversationId: item.conversationId,
                    messages: item.messages
                )
                let final = try await waitForCompletion(client: client, id: created.id, initial: created)

                if final.status == "done" || final.status == "cancelled" {
                    if !final.text.isEmpty, !Self.alreadyInConversation(final.text, conversationId: item.conversationId, store: store) {
                        store.append(
                            DisplayMessage(role: .assistant, text: final.text, at: Date()),
                            to: item.conversationId
                        )
                        ToastCenter.shared.show(.success, "Message en attente envoyé")
                        Haptics.play(.success)
                    }
                } else if final.status == "failed" {
                    ToastCenter.shared.show(.error, final.error ?? "L'envoi en attente a échoué.")
                }

                remove(item.id)
            } catch let error as SyntaxServerError {
                switch error {
                case .network:
                    // Toujours hors-ligne : on réessaiera au prochain retour.
                    return
                case .quotaExceeded(let quota):
                    ToastCenter.shared.show(.error, "Quota atteint (\(quota.used)/\(quota.limit)). Message en attente annulé.")
                    remove(item.id)
                case .unauthorized:
                    ToastCenter.shared.show(.error, "Clé refusée : message en attente annulé.")
                    remove(item.id)
                default:
                    ToastCenter.shared.show(.error, error.errorDescription ?? "Envoi en attente impossible.")
                    remove(item.id)
                }
            } catch {
                ToastCenter.shared.show(.error, "Envoi en attente impossible.")
                remove(item.id)
            }
        }
    }

    /// Vrai si la réponse est déjà dans la conversation (affichée pendant le streaming
    /// ou récupérée par la reprise), ou si la conversation n'existe plus.
    private static func alreadyInConversation(_ text: String, conversationId: String, store: ConversationStore) -> Bool {
        guard let conversation = store.conversation(conversationId) else { return true }
        return conversation.messages.suffix(4).contains { $0.role == .assistant && $0.text == text }
    }

    private func waitForCompletion(
        client: SyntaxServerClient,
        id: String,
        initial: GenerationSnapshot
    ) async throws -> GenerationSnapshot {
        var snapshot = initial
        let terminal = ["done", "cancelled", "failed", "interrupted"]
        var loops = 0
        while !terminal.contains(snapshot.status) {
            try await Task.sleep(nanoseconds: 900_000_000)
            snapshot = try await client.generation(id: id)
            loops += 1
            if loops > 600 { break } // ~9 minutes maximum
        }
        return snapshot
    }

    private func remove(_ id: String) {
        pending.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? SyntaxJSON.decoder.decode([PendingRequest].self, from: data) else { return }
        pending = decoded
    }

    private func save() {
        if let data = try? SyntaxJSON.encoder.encode(pending) {
            try? data.write(to: fileURL)
        }
    }
}
