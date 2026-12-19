import AppIntents

/// « Nouvelle conversation avec Syntax » : ouvre l'app sur un nouveau chat.
struct NewSyntaxChatIntent: AppIntent {
    static var title: LocalizedStringResource = "Nouvelle conversation"
    static var description = IntentDescription("Ouvre Syntax sur un nouveau chat.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "pendingNewChat")
        return .result()
    }
}

struct SyntaxShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewSyntaxChatIntent(),
            phrases: [
                "Nouvelle conversation avec \(.applicationName)",
                "Ouvre un nouveau chat dans \(.applicationName)",
            ],
            shortTitle: "Nouveau chat",
            systemImageName: "square.and.pencil"
        )
    }
}
