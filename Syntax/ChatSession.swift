import Foundation

// Discussion d'une conversation : envoie les messages, gère les outils, sauvegarde les réponses
@MainActor
final class ChatSession: ObservableObject {
    @Published var busy = false
    @Published var errorText: String?
    @Published var quota: Quota?

    private let conversationID: String
    private let store: ConversationStore
    private let maxToolSteps = 5
    private let maxHistory = 20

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

    func send(_ text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !busy else { return }

        store.append(DisplayMessage(role: .user, text: clean), to: conversationID)
        busy = true
        errorText = nil
        defer { busy = false }

        guard ServerCredentials.isConfigured else {
            errorText = SyntaxServerError.notConfigured.errorDescription
            Haptics.play(.error)
            return
        }

        let defaults = UserDefaults.standard
        let model = AIModel(rawValue: defaults.string(forKey: "aiModel") ?? "") ?? .free
        let client = SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: model
        )
        var working = history()

        do {
            for _ in 0..<maxToolSteps {
                let (reply, quota) = try await client.chat(working, tools: ToolBox.specs)
                self.quota = quota ?? self.quota
                working.append(reply)

                if let calls = reply.tool_calls, !calls.isEmpty {
                    for call in calls {
                        let result = ToolBox.run(name: call.function.name, arguments: call.function.arguments)
                        working.append(APIMessage(role: "tool", content: result, tool_name: call.function.name))
                    }
                    continue
                }

                let answer = reply.content ?? ""
                store.append(DisplayMessage(role: .assistant, text: answer), to: conversationID)
                Haptics.play(.success)
                NotificationPrefs.notifyIfEnabled(kind: .reply, title: "Syntax a répondu", body: answer)
                ToastCenter.shared.show(.success, "Réponse reçue")
                return
            }

            let text = "Je n'ai pas réussi à terminer en \(maxToolSteps) étapes."
            store.append(DisplayMessage(role: .assistant, text: text), to: conversationID)
            Haptics.play(.warning)
            NotificationPrefs.notifyIfEnabled(kind: .reply, title: "Syntax a répondu", body: text)
        } catch let error as SyntaxServerError {
            handle(error)
        } catch {
            handle(.network(error))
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
