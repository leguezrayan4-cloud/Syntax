import AppIntents
import Foundation

extension Notification.Name {
    static let syntaxNewConversation = Notification.Name("syntax.newConversation")
}

/// Raccourci Siri / Shortcuts / bouton Action : ouvre l'app sur une nouvelle
/// conversation. L'app crée la conversation dès qu'elle revient au premier plan.
struct NewConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Nouvelle conversation"
    static var description = IntentDescription("Ouvre Syntax sur une nouvelle conversation vide.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            UserDefaults.standard.set(true, forKey: "pendingNewConversation")
            NotificationCenter.default.post(name: .syntaxNewConversation, object: nil)
        }
        return .result()
    }
}

struct SyntaxShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewConversationIntent(),
            phrases: [
                "Nouvelle conversation avec \(.applicationName)",
                "Ouvre une conversation dans \(.applicationName)"
            ],
            shortTitle: "Nouvelle conversation",
            systemImageName: "square.and.pencil"
        )
    }
}
