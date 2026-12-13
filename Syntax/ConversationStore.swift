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
    @Published private(set) var projects: [Project] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("conversations.json")
    }()

    private let projectsFileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("projects.json")
    }()

    init() {
        load()
        loadProjects()
    }

    /// Conversations visibles (les tombstones ne s'affichent jamais).
    var visible: [Conversation] { conversations.filter { !$0.deleted } }

    func conversation(_ id: String) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func project(_ id: String) -> Project? {
        projects.first { $0.id == id }
    }

    /// Conversations qui ne sont dans aucun projet.
    var unassignedConversations: [Conversation] {
        visible.filter { $0.projectId == nil }
    }

    /// Conversations d'un projet donné.
    func conversations(in project: Project) -> [Conversation] {
        visible.filter { $0.projectId == project.id }
    }

    // MARK: - Conversations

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
        conversations[index].lastInteractionAt = Date()  // remise à zéro du timer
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
        // lastInteractionAt n'est PAS modifié : l'épinglage ne remet pas le timer à zéro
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

    /// Modifie un message utilisateur (édition) et met à jour le timer.
    func editMessage(conversationId: String, messageId: UUID, newText: String) {
        guard let cIndex = conversations.firstIndex(where: { $0.id == conversationId }),
              let mIndex = conversations[cIndex].messages.firstIndex(where: { $0.id == messageId }),
              conversations[cIndex].messages[mIndex].role == .user else { return }
        conversations[cIndex].messages[mIndex].text = newText
        conversations[cIndex].messages[mIndex].edited = true
        conversations[cIndex].updatedAt = Date()
        conversations[cIndex].lastInteractionAt = Date()
        sortAndSave()
        Task { await push() }
    }

    /// Remplace le texte d'une réponse existante (régénération ciblée) sans
    /// toucher aux autres messages.
    func replaceAssistant(_ messageId: UUID, in id: String, text: String, activities: [ActivityLine]?) {
        guard let cIndex = conversations.firstIndex(where: { $0.id == id }),
              let mIndex = conversations[cIndex].messages.firstIndex(where: { $0.id == messageId }),
              conversations[cIndex].messages[mIndex].role == .assistant else { return }
        conversations[cIndex].messages[mIndex].text = text
        conversations[cIndex].messages[mIndex].activities = activities
        conversations[cIndex].updatedAt = Date()
        conversations[cIndex].lastInteractionAt = Date()
        sortAndSave()
        Task { await push() }
    }

    /// Supprime une ou plusieurs conversations. Pose un tombstone localement
    /// (masqué immédiatement de l'UI via `visible`) et propage au serveur.
    /// Si une génération est en cours, on demande son arrêt côté serveur.
    func delete(_ ids: Set<String>, cancelGenerations: [String] = []) {
        guard !ids.isEmpty else { return }
        let now = Date()
        for index in conversations.indices where ids.contains(conversations[index].id) {
            conversations[index].deleted = true
            conversations[index].updatedAt = now
            conversations[index].messages = [] // on ne garde pas le contenu supprimé sur le serveur
        }
        save()
        Task { await push() }

        // Annuler les générations en cours pour ces conversations
        for convId in cancelGenerations {
            Task { await cancelGenerationForConversation(convId) }
        }
    }

    func delete(_ id: String) { delete([id]) }

    /// Demande l'arrêt d'une génération en cours pour une conversation donnée.
    private func cancelGenerationForConversation(_ conversationId: String) async {
        let client = SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: AIModel(rawValue: UserDefaults.standard.string(forKey: "aiModel") ?? "") ?? .free
        )
        do {
            let list = try await client.generations(conversationId: conversationId)
            if let active = list.first(where: { ["queued", "running"].contains($0.status) }) {
                _ = try? await client.cancelGeneration(id: active.id)
            }
        } catch {
            // Ignore : hors ligne, le serveur gérera à la reconnexion
        }
    }

    // MARK: - Projets

    func createProject(name: String) {
        let project = Project(name: name)
        projects.append(project)
        saveProjects()
        Task { await pushProjects() }
    }

    func deleteProject(_ id: String) {
        // On retire le projet des conversations qui y étaient (elles reviennent non assignées)
        for index in conversations.indices where conversations[index].projectId == id {
            conversations[index].projectId = nil
        }
        projects.removeAll { $0.id == id }
        save()
        saveProjects()
        Task { await push() }
        Task { await pushProjects() }
    }

    func addConversations(_ conversationIds: [String], to projectId: String) {
        for cid in conversationIds {
            if let index = conversations.firstIndex(where: { $0.id == cid }) {
                conversations[index].projectId = projectId
            }
        }
        sortAndSave()
        Task { await push() }
    }

    func removeConversationFromProject(_ conversationId: String) {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }) else { return }
        conversations[index].projectId = nil
        sortAndSave()
        Task { await push() }
    }

    func toggleProjectShared(_ id: String) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].isShared.toggle()
        if projects[index].isShared && !projects[index].members.contains("local-user") {
            projects[index].members.append("local-user")
        }
        saveProjects()
        Task { await pushProjects() }
    }

    func renameProject(_ id: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].name = clean
        saveProjects()
        Task { await pushProjects() }
    }

    func addMember(_ userId: String, to projectId: String) {
        let clean = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let index = projects.firstIndex(where: { $0.id == projectId }),
              !projects[index].members.contains(clean),
              !projects[index].banned.contains(clean) else { return }
        projects[index].members.append(clean)
        saveProjects()
        Task { await pushProjects() }
    }

    func removeMember(_ userId: String, from projectId: String) {
        guard let index = projects.firstIndex(where: { $0.id == projectId }) else { return }
        projects[index].members.removeAll { $0 == userId }
        saveProjects()
        Task { await pushProjects() }
    }

    func banMember(_ userId: String, from projectId: String) {
        guard let index = projects.firstIndex(where: { $0.id == projectId }) else { return }
        projects[index].members.removeAll { $0 == userId }
        if !projects[index].banned.contains(userId) { projects[index].banned.append(userId) }
        saveProjects()
        Task { await pushProjects() }
    }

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

    // MARK: - Projets persistence

    private func loadProjects() {
        guard let data = try? Data(contentsOf: projectsFileURL),
              let decoded = try? SyntaxJSON.decoder.decode([Project].self, from: data) else { return }
        projects = decoded
    }

    private func saveProjects() {
        if let data = try? SyntaxJSON.encoder.encode(projects) {
            try? data.write(to: projectsFileURL)
        }
    }

    private func pushProjects() async {
        guard ServerCredentials.isConfigured else { return }
        do {
            let merged = try await client().pushProjects(projects)
            reconcileProjects(with: merged)
        } catch {
            // Ignore hors-ligne
        }
    }

    private func reconcileProjects(with remote: [Project]) {
        var byId = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        for remoteProj in remote {
            if let local = byId[remoteProj.id] {
                if remoteProj.createdAt >= local.createdAt {
                    byId[remoteProj.id] = remoteProj
                }
            } else {
                byId[remoteProj.id] = remoteProj
            }
        }
        projects = Array(byId.values).sorted { $0.createdAt > $1.createdAt }
        saveProjects()
    }
}
