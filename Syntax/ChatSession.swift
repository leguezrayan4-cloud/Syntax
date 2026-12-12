import Foundation

// Discussion d'une conversation : envoie les messages, gère les outils, sauvegarde les réponses
@MainActor
final class ChatSession: ObservableObject {
    @Published var busy = false
    @Published var errorText: String?

    private let conversationID: UUID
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

    init(conversationID: UUID, store: ConversationStore) {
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

        let defaults = UserDefaults.standard
        let model = AIModel(rawValue: defaults.string(forKey: "aiModel") ?? "") ?? .free
        let notify = defaults.object(forKey: "notificationsEnabled") as? Bool ?? true
        let client = OllamaClient(baseURL: AppConfig.ollamaBaseURL, model: model.ollamaName)
        var working = history()

        do {
            for _ in 0..<maxToolSteps {
                let reply = try await client.chat(working, tools: ToolBox.specs)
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
                Haptics.play()
                if notify {
                    Notifier.send(title: "Syntax a répondu", body: answer)
                }
                return
            }

            let text = "Je n'ai pas réussi à terminer en \(maxToolSteps) étapes."
            store.append(DisplayMessage(role: .assistant, text: text), to: conversationID)
            Haptics.play(.warning)
            if notify {
                Notifier.send(title: "Syntax a répondu", body: text)
            }
        } catch {
            let message = "Le serveur est injoignable. Vérifie que le PC est allumé."
            errorText = message
            Haptics.play(.error)
            if notify {
                Notifier.send(title: "Syntax n'a pas pu répondre", body: message)
            }
        }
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
