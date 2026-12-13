import Foundation

/// Liste des conversations : sauvegardée en local ET synchronisée avec
/// Syntax Server pour que plusieurs appareils partagent le même historique.
///
/// Stratégie de synchronisation (volontairement simple, cohérente avec le
/// serveur) :
/// - Chaque conversation a un `id` stable (chaîne) et un `updatedAt`.
/// - À chaque modification locale, on sauvegarde en local IMMÉDIATEMENT
///   (aucune perte si le réseau est coupé), puis on pousse vers le serveur
///   en tâche de fond (best-effort).
/// - Le serveur fusionne par id en gardant la version la plus récente et
///   nous renvoie l'état fusionné, qu'on réconcilie localement.
/// - Une suppression pose un tombstone (`deleted = true`) au lieu de faire
///   disparaître l'entrée, pour que la suppression se propage aux autres
///   appareils au lieu d'être annulée par leur prochaine synchronisation.
/// - `SyncService` écoute le flux SSE `/api/events` et déclenche un `pull()`
///   quand un AUTRE appareil a poussé des changements.
@MainActor
final class ConversationStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncError: String?

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("conversations.json")
    }()

    init() {
        load()
    }

    /// Conversations visibles (les tombstones ne s'affichent jamais).
    var visible: [Conversation] { conversations.filter { !$0.deleted } }

    func conversation(_ id: String) -> Conversation? {
        conversations.first { $0.id == id }
    }

    @discardableResult
    func create(title: String = "Nouvelle conversation") -> String {
        let conversation = Conversation(title: title)
        conversations.insert(conversation, at: 0)
        save()
        Task { await push() }
        return conversation.id
    }

    func append(_ message: DisplayMessage, to id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].messages.append(message)
        conversations[index].updatedAt = Date()
        let userCount = conversations[index].messages.filter { $0.role == .user }.count
        if message.role == .user, userCount == 1, !conversations[index].autoTitleDone {
            conversations[index].title = Self.title(from: message.text)
        }
        sortAndSave()
        Task { await push() }
    }

    /// Retire la dernière réponse de l'assistant (utilisé par « Régénérer »).
    func removeLastAssistant(from id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }),
              conversations[index].messages.last?.role == .assistant else { return }
        conversations[index].messages.removeLast()
        conversations[index].updatedAt = Date()
        sortAndSave()
        Task { await push() }
    }

    func togglePin(_ id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].pinned.toggle()
        conversations[index].updatedAt = Date()
        sortAndSave()
        Haptics.play(.importantAction)
        Task { await push() }
    }

    /// Titre proposé par l'IA : uniquement si l'utilisateur n'a pas renommé.
    func applyAutoTitle(_ id: String, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }),
              !conversations[index].autoTitleDone else { return }
        conversations[index].title = String(clean.prefix(60))
        conversations[index].autoTitleDone = true
        conversations[index].updatedAt = Date()
        sortAndSave()
        Task { await push() }
    }

    func rename(_ id: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = clean
        conversations[index].autoTitleDone = true
        conversations[index].updatedAt = Date()
        save()
        Task { await push() }
    }

    /// Supprime une ou plusieurs conversations. Pose un tombstone localement
    /// (masqué immédiatement de l'UI via `visible`) et propage au serveur.
    func delete(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let now = Date()
        for index in conversations.indices where ids.contains(conversations[index].id) {
            conversations[index].deleted = true
            conversations[index].updatedAt = now
            conversations[index].messages = [] // on ne garde pas le contenu supprimé sur le serveur
        }
        save()
        Task { await push() }
    }

    func delete(_ id: String) { delete([id]) }

    // MARK: - Synchronisation serveur

    private func client() -> SyntaxServerClient {
        SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: AIModel(rawValue: UserDefaults.standard.string(forKey: "aiModel") ?? "") ?? .free
        )
    }

    /// Envoie l'état local au serveur, puis réconcilie avec ce qu'il renvoie
    /// (il peut contenir des changements faits par un autre appareil).
    func push() async {
        guard ServerCredentials.isConfigured else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let merged = try await client().pushConversations(conversations)
            reconcile(with: merged)
            lastSyncError = nil
        } catch {
            // Hors-ligne ou serveur éteint : on garde la copie locale, ce
            // n'est pas une erreur bloquante pour l'utilisateur.
            lastSyncError = error.localizedDescription
        }
    }

    /// Récupère l'état serveur (ex: suite à une notification SSE) et
    /// réconcilie avec l'état local.
    func pull() async {
        guard ServerCredentials.isConfigured else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let remote = try await client().fetchConversations()
            reconcile(with: remote)
            lastSyncError = nil
        } catch {
            lastSyncError = error.localizedDescription
        }
    }

    /// Fusionne une liste distante avec l'état local : la version la plus
    /// récente par id gagne (y compris les tombstones).
    private func reconcile(with remote: [Conversation]) {
        var byId = Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) })
        for remoteConv in remote {
            if let local = byId[remoteConv.id] {
                if remoteConv.updatedAt >= local.updatedAt {
                    byId[remoteConv.id] = remoteConv
                }
            } else {
                byId[remoteConv.id] = remoteConv
            }
        }
        conversations = Self.ordered(Array(byId.values))
        save()
    }

    private static func ordered(_ list: [Conversation]) -> [Conversation] {
        list.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.updatedAt > b.updatedAt
        }
    }

    private static func title(from text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > 40 ? String(clean.prefix(40)) + "…" : clean
    }

    private func sortAndSave() {
        conversations = Self.ordered(conversations)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? SyntaxJSON.decoder.decode([Conversation].self, from: data) else { return }
        conversations = Self.ordered(decoded)
    }

    private func save() {
        if let data = try? SyntaxJSON.encoder.encode(conversations) {
            try? data.write(to: fileURL)
        }
    }
}
