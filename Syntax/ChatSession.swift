import Foundation

// Discussion d'une conversation.
// La génération est faite par le serveur : l'app crée la génération, lit ses
// événements à partir d'un curseur, peut l'arrêter, et la reprend à la réouverture.
@MainActor
final class ChatSession: ObservableObject {
    @Published var busy = false
    @Published var errorText: String?
    @Published var quota: Quota?
    @Published var draft = ""           // texte reçu pendant la génération
    @Published var activity: String?    // dernière étape réelle signalée par le serveur

    private let conversationID: String
    private let store: ConversationStore
    private let maxHistory = 20
    private var currentID: String?

    private static let terminalStatuses: Set<String> = ["done", "cancelled", "failed", "interrupted"]

    private let systemPrompt = """
    Tu es un assistant rigoureux.
    - Pour tout calcul, utilise l'outil calculator. Ne calcule jamais de tête.
    - Pour toute question sur la date ou l'heure, utilise current_time.
    - Si tu ne sais pas, dis-le clairement au lieu de deviner.
    - Réponds en français, de façon courte et exacte.
    """

    init(conversationID: String, store: ConversationStore) {
        self.conversationID = conversationID
        self.store = store
    }

    private func makeClient() -> SyntaxServerClient {
        let defaults = UserDefaults.standard
        let model = AIModel(rawValue: defaults.string(forKey: "aiModel") ?? "") ?? .free
        return SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: model
        )
    }

    /// Envoie un message : enregistrement local, puis création d'une génération serveur.
    func send(_ text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !busy else { return }

        guard ServerCredentials.isConfigured else {
            errorText = SyntaxServerError.notConfigured.errorDescription
            Haptics.play(.error)
            return
        }

        store.append(DisplayMessage(role: .user, text: clean), to: conversationID)
        busy = true
        errorText = nil
        draft = ""
        activity = nil

        let client = makeClient()
        do {
            let created = try await client.createGeneration(
                requestId: UUID().uuidString,
                conversationId: conversationID,
                messages: history()
            )
            if let newQuota = created.quota { quota = newQuota }
            currentID = created.id
            await follow(client, id: created.id)
        } catch let error as SyntaxServerError {
            busy = false
            handle(error)
        } catch {
            busy = false
            handle(.network(error))
        }
    }

    /// Reprend l'affichage d'une génération encore active (après fermeture de l'app).
    func resumeIfNeeded() async {
        guard !busy, ServerCredentials.isConfigured else { return }
        let client = makeClient()
        guard let list = try? await client.generations(conversationId: conversationID),
              let active = list.first(where: { $0.status == "queued" || $0.status == "running" })
        else { return }

        busy = true
        errorText = nil
        draft = ""
        activity = nil
        currentID = active.id
        await follow(client, id: active.id)
    }

    /// Arrête la génération côté serveur. La réponse partielle est conservée.
    func stop() {
        guard let id = currentID else { return }
        let client = makeClient()
        Task { _ = try? await client.cancelGeneration(id: id) }
    }

    // Lit les événements depuis le curseur jusqu'à un statut final.
    private func follow(_ client: SyntaxServerClient, id: String) async {
        defer {
            busy = false
            currentID = nil
            activity = nil
        }

        var cursor = 0
        while true {
            do {
                let page = try await client.events(id: id, after: cursor)
                for event in page.events {
                    cursor = max(cursor, event.seq)
                    switch event.type {
                    case "token":
                        draft += event.data?.text ?? ""
                    case "activity":
                        activity = event.data?.label
                    default:
                        break
                    }
                }
                if Self.terminalStatuses.contains(page.status) {
                    await finish(client, id: id, status: page.status)
                    return
                }
            } catch {
                // Connexion perdue : la génération continue sur le serveur.
                // Elle sera reprise à la prochaine ouverture de la conversation.
                errorText = "Connexion interrompue. La génération continue sur le serveur."
                return
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    // Enregistre la réponse finale, source de vérité : le texte du serveur.
    private func finish(_ client: SyntaxServerClient, id: String, status: String) async {
        let snapshot = try? await client.generation(id: id)
        let text = snapshot?.text ?? draft
        draft = ""

        if !text.isEmpty {
            store.append(DisplayMessage(role: .assistant, text: text), to: conversationID)
        }

        switch status {
        case "done":
            Haptics.play(.success)
            NotificationPrefs.notifyIfEnabled(kind: .reply, title: "Syntax a répondu", body: text)
            ToastCenter.shared.show(.success, "Réponse reçue")
        case "cancelled":
            ToastCenter.shared.show(.info, "Génération arrêtée")
        case "interrupted":
            errorText = "Le serveur a redémarré pendant la génération. La réponse partielle est conservée."
            Haptics.play(.warning)
        default:
            handle(.server(500, snapshot?.error ?? "La génération a échoué."))
        }
    }

    private func handle(_ error: SyntaxServerError) {
        if case .quotaExceeded(let q) = error { quota = q }
        let message = error.errorDescription ?? "Erreur inconnue."
        errorText = message
        Haptics.play(.error)
        NotificationPrefs.notifyIfEnabled(kind: .error, title: "Syntax n'a pas pu répondre", body: message)
        ToastCenter.shared.show(.error, message)
    }

    // Message système + les derniers échanges de cette conversation
    private func history() -> [APIMessage] {
        let recent = (store.conversation(conversationID)?.messages ?? []).suffix(maxHistory)
        let messages = recent.map { message in
            APIMessage(role: message.role == .user ? "user" : "assistant", content: message.text)
        }
        return [APIMessage(role: "system", content: systemPrompt)] + messages
    }
}
