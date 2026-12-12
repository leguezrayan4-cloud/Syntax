import Foundation

// Liste des conversations, sauvegardée dans le dossier de l'app
@MainActor
final class ConversationStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("conversations.json")
    }()

    init() {
        load()
    }

    func conversation(_ id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    @discardableResult
    func create() -> UUID {
        let conversation = Conversation(title: "Nouvelle conversation")
        conversations.insert(conversation, at: 0)
        save()
        return conversation.id
    }

    func append(_ message: DisplayMessage, to id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].messages.append(message)
        conversations[index].updatedAt = Date()
        // Le titre prend le début du premier message de l'utilisateur
        let userCount = conversations[index].messages.filter { $0.role == .user }.count
        if message.role == .user, userCount == 1 {
            conversations[index].title = Self.title(from: message.text)
        }
        sortAndSave()
    }

    func rename(_ id: UUID, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = clean
        save()
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        save()
    }

    func delete(_ ids: Set<UUID>) {
        conversations.removeAll { ids.contains($0.id) }
        save()
    }

    func duplicate(_ id: UUID) {
        guard let original = conversation(id) else { return }
        var copy = Conversation(title: original.title + " (copie)", messages: original.messages)
        copy.updatedAt = Date()
        conversations.insert(copy, at: 0)
        save()
    }

    func refresh() async {
        // Recharge le stockage local. La synchronisation entre appareils nécessite le serveur Syntax.
        load()
    }

    private static func title(from text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > 40 ? String(clean.prefix(40)) + "…" : clean
    }

    private func sortAndSave() {
        conversations.sort { $0.updatedAt > $1.updatedAt }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Conversation].self, from: data) else { return }
        conversations = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(conversations) {
            try? data.write(to: fileURL)
        }
    }
}
