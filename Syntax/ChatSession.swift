import Foundation

// Discussion d'une conversation.
// La génération est faite par le serveur : l'app crée la génération, lit ses
// événements à partir d'un curseur, peut l'arrêter, et la reprend à la
// réouverture. Même si l'app est fermée, le serveur continue et la réponse
// est récupérée au prochain affichage de la conversation.
@MainActor
final class ChatSession: ObservableObject {
    @Published var busy = false
    @Published var errorText: String?
    @Published var quota: Quota?
    @Published var draft = ""              // texte reçu pendant la génération
    @Published var activity: String?       // dernière étape signalée par le serveur
    @Published var activities: [String] = []   // lignes d'activité persistantes
    @Published var recoveredText: String?

    private let conversationID: String
    private let store: ConversationStore
    private var currentID: String?

    private static let terminalStatuses: Set<String> = ["done", "cancelled", "failed", "interrupted"]
    private static let activeStatuses: Set<String> = ["queued", "running"]

    /// Libellés techniques côté serveur à ne jamais afficher à l'utilisateur.
    private static let hiddenActivityLabels: Set<String> = [
        "Demande reçue", "Connexion à Ollama", "Connexion à ollama",
        "Génération de la réponse", "Rédaction de la réponse",
        "Modèle sans outils, réponse directe"
    ]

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

    /// Envoie un message : enregistrement local immédiat, puis création d'une
    /// génération côté serveur. En cas de coupure réseau, la requête complète
    /// est mise en file d'attente et rejouée automatiquement plus tard.
    func send(_ text: String, images: [Data] = [], fileName: String? = nil) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!clean.isEmpty || !images.isEmpty), !busy else { return }

        store.append(
            DisplayMessage(
                role: .user,
                text: clean,
                images: images.isEmpty ? nil : images,
                fileName: fileName
            ),
            to: conversationID
        )
        recoveredText = nil
        await dispatch()
    }

    /// Régénère la dernière réponse de l'assistant : retire celle-ci, puis
    /// renvoie la même demande. Cible toujours le dernier message assistant,
    /// même si d'autres messages utilisateur ont été envoyés entre-temps.
    func regenerate() async {
        guard !busy, let conversation = store.conversation(conversationID) else { return }
        if conversation.messages.last?.role == .assistant {
            store.removeLastAssistant(from: conversationID)
        }
        guard store.conversation(conversationID)?.messages.last?.role == .user else { return }
        recoveredText = nil
        await dispatch()
    }

    private func dispatch() async {
        guard let conversation = store.conversation(conversationID) else { return }

        busy = true
        errorText = nil
        draft = ""
        activity = nil
        activities = []

        let client = makeClient()
        let requestId = UUID().uuidString
        let messages = PromptBuilder.messages(for: conversation)

        do {
            let created = try await client.createGeneration(
                requestId: requestId,
                conversationId: conversationID,
                messages: messages
            )
            if let newQuota = created.quota { quota = newQuota }
            currentID = created.id

            if Self.terminalStatuses.contains(created.status) {
                await finish(client, id: created.id, status: created.status, fallbackText: created.text)
            } else {
                await follow(client, id: created.id)
            }
        } catch let error as SyntaxServerError {
            busy = false
            currentID = nil
            if case .network = error {
                OfflineQueue.shared.enqueue(
                    conversationId: conversationID,
                    requestId: requestId,
                    messages: messages
                )
                errorText = "Hors ligne : le message partira tout seul dès que le réseau reviendra."
                ToastCenter.shared.show(.info, "Message mis en attente")
                Haptics.play(.warning)
            } else {
                handle(error)
            }
        } catch {
            busy = false
            currentID = nil
            handle(.network(error))
        }
    }

    /// Reprend l'affichage d'une génération active, ou récupère la réponse
    /// d'une génération terminée pendant que l'app était fermée.
    func resumeIfNeeded() async {
        guard !busy else { return }
        let client = makeClient()

        await refreshQuota()

        guard let list = try? await client.generations(conversationId: conversationID),
              let latest = list.first else { return }

        if Self.activeStatuses.contains(latest.status) {
            busy = true
            errorText = nil
            draft = ""
            activity = nil
            activities = []
            currentID = latest.id
            await follow(client, id: latest.id)
            return
        }

        guard let conversation = store.conversation(conversationID),
              let last = conversation.messages.last,
              last.role == .user else { return }

        // Ne récupère que si la génération est plus récente que le message
        // local (sinon c'est une ancienne génération déjà traitée).
        if let raw = latest.createdAt, let created = Self.parseISO(raw), created < last.at {
            return
        }

        switch latest.status {
        case "done":
            if !latest.text.isEmpty {
                store.append(DisplayMessage(role: .assistant, text: latest.text, at: Date()), to: conversationID)
                Haptics.play(.success)
            }
            Task { [weak self] in await self?.generateTitleIfNeeded(client) }
        case "cancelled":
            if !latest.text.isEmpty {
                store.append(DisplayMessage(role: .assistant, text: latest.text, at: Date()), to: conversationID)
                ToastCenter.shared.show(.info, "Réponse partielle récupérée")
            } else {
                // Ligne d'activité persistante pour l'annulation
                recordActivity("Génération annulée")
            }
        case "interrupted":
            errorText = "Le serveur a redémarré pendant la génération. La réponse partielle est conservée."
            if !latest.text.isEmpty {
                store.append(DisplayMessage(role: .assistant, text: latest.text, at: Date()), to: conversationID)
            }
        case "failed":
            errorText = latest.error ?? "La génération a échoué."
        default:
            break
        }
    }

    /// Arrête la génération côté serveur. La réponse partielle est conservée.
    func stop() {
        guard let id = currentID else { return }
        activity = "Arrêt demandé…"
        let client = makeClient()
        Task { _ = try? await client.cancelGeneration(id: id) }
    }

    func refreshQuota() async {
        if let newQuota = try? await makeClient().quota() {
            quota = newQuota
        }
    }

    // Lit les événements depuis le curseur jusqu'à un statut final.
    private func follow(_ client: SyntaxServerClient, id: String) async {
        defer {
            busy = false
            currentID = nil
            activity = nil
            // Les activités restent visibles : on ne les vide pas à la fin.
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
                        recordActivity(event.data?.label)
                    default:
                        break
                    }
                }
                if Self.terminalStatuses.contains(page.status) {
                    await finish(client, id: id, status: page.status, fallbackText: nil)
                    return
                }
            } catch {
                // Connexion perdue : la génération continue sur le serveur.
                // Elle sera reprise à la prochaine ouverture de la conversation.
                errorText = "Connexion interrompue. La génération continue sur le serveur."
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    // Enregistre la réponse finale, source de vérité : le texte du serveur.
    private func finish(_ client: SyntaxServerClient, id: String, status: String, fallbackText: String?) async {
        let snapshot = try? await client.generation(id: id)
        let text = snapshot?.text ?? fallbackText ?? draft
        draft = ""

        if !text.isEmpty {
            appendAssistantIfNeeded(text)
        }

        switch status {
        case "done":
            Haptics.play(.success)
            NotificationPrefs.notifyIfEnabled(kind: .reply, title: "Syntax a répondu", body: text)
            ToastCenter.shared.show(.success, "Réponse reçue")
            // Le titre ne doit pas bloquer la saisie : il arrive après coup.
            Task { [weak self] in await self?.generateTitleIfNeeded(client) }
        case "cancelled":
            // Ligne d'activité persistante pour l'annulation
            recordActivity("Génération annulée")
            ToastCenter.shared.show(.info, "Génération arrêtée")
        case "interrupted":
            errorText = "Le serveur a redémarré pendant la génération. La réponse partielle est conservée."
            Haptics.play(.warning)
        default:
            handle(.server(500, snapshot?.error ?? "La génération a échoué."))
        }
    }

    private func appendAssistantIfNeeded(_ text: String) {
        let last = store.conversation(conversationID)?.messages.last
        if last?.role == .assistant, last?.text == text { return }
        store.append(DisplayMessage(role: .assistant, text: text, at: Date()), to: conversationID)
    }

    private func generateTitleIfNeeded(_ client: SyntaxServerClient) async {
        guard let conversation = store.conversation(conversationID),
              !conversation.autoTitleDone,
              conversation.messages.count >= 2 else { return }

        if let title = try? await client.generateTitle(messages: PromptBuilder.messages(for: conversation)) {
            store.applyAutoTitle(conversationID, title: title)
        }
    }

    private func recordActivity(_ label: String?) {
        guard let label, !label.isEmpty else { return }
        // Ne jamais afficher les lignes techniques côté serveur
        guard !Self.hiddenActivityLabels.contains(label) else { return }
        activity = label
        if activities.last != label {
            activities.append(label)
            // On ne limite plus le nombre : les lignes restent visibles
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

    private static func parseISO(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}
