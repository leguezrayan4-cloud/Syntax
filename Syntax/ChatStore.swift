import Foundation

// Boucle de raisonnement : l'IA peut appeler des outils, puis répond.
// Chaque réponse finale vient après avoir utilisé les outils nécessaires.
@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [DisplayMessage] = []
    @Published var busy = false
    @Published var error: String?

    private let maxToolSteps = 5
    private var history: [APIMessage] = [
        APIMessage(role: "system", content: """
        Tu es un assistant rigoureux.
        - Pour tout calcul, utilise l'outil calculator. Ne calcule jamais de tête.
        - Pour toute question sur la date ou l'heure, utilise current_time.
        - Si tu ne sais pas, dis-le clairement au lieu de deviner.
        - Réponds en français, de façon courte et exacte.
        """)
    ]

    func send(_ text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !busy else { return }

        messages.append(DisplayMessage(role: .user, text: clean))
        history.append(APIMessage(role: "user", content: clean))
        busy = true
        error = nil
        defer { busy = false }

        let base = UserDefaults.standard.string(forKey: "ollamaURL") ?? "http://100.96.88.93:11434"
        let model = UserDefaults.standard.string(forKey: "ollamaModel") ?? "llama3.1"
        let client = OllamaClient(baseURL: base, model: model)

        do {
            for _ in 0..<maxToolSteps {
                let reply = try await client.chat(history, tools: ToolBox.specs)
                history.append(reply)

                if let calls = reply.tool_calls, !calls.isEmpty {
                    for call in calls {
                        let result = ToolBox.run(name: call.function.name, arguments: call.function.arguments)
                        history.append(APIMessage(role: "tool", content: result, tool_name: call.function.name))
                    }
                    continue
                }

                messages.append(DisplayMessage(role: .assistant, text: reply.content ?? ""))
                trimHistory()
                return
            }
            messages.append(DisplayMessage(role: .assistant, text: "Je n'ai pas réussi à terminer en \(maxToolSteps) étapes d'outils."))
        } catch {
            self.error = "Ollama est injoignable : \(error.localizedDescription)"
        }
    }

    func reset() {
        messages = []
        history = Array(history.prefix(1))
    }

    // Garde le message système et les 30 derniers échanges
    private func trimHistory() {
        let limit = 30
        if history.count > limit + 1 {
            history = [history[0]] + history.suffix(limit)
        }
    }
}
