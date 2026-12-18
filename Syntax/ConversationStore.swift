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

    /// Conversations dans la corbeille (les plus récemment supprimées d'abord).
    var trash: [Conversation] {
        conversations
            .filter { $0.deleted }
            .sorted { ($0.deletedAt ?? $0.updatedAt) > ($1.deletedAt ?? $1.updatedAt) }
    }

    /// Durée de conservation dans la corbeille avant purge définitive.
    private static let trashRetention: TimeInterval = 30 * 24 * 60 * 60

    /// Retire les conversations de la corbeille depuis plus de 30 jours.
    private static func purged(_ list: [Conversation]) -> [Conversation] {
        let cutoff = Date().addingTimeInterval(-trashRetention)
        return list.filter { conversation in
            guard conversation.deleted else { return true }
            return (conversation.deletedAt ?? conversation.updatedAt) >= cutoff
        }
    }

    /// Date d'`updatedAt` strictement postérieure à la précédente (à la seconde,
    /// précision du format ISO 8601 encodé) : la dernière mutation gagne toujours
    /// à la fusion, même pour deux actions faites dans la même seconde.
    @discardableResult
    private func touch(_ index: Int, now: Date = Date()) -> Date {
        let previous = conversations[index].updatedAt.timeIntervalSince1970.rounded(.down)
        let current = now.timeIntervalSince1970.rounded(.down)
        let next = Date(timeIntervalSince1970: max(current, previous + 1))
        conversations[index].updatedAt = next
        return next
    }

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
        let now = Date()
        conversations[index].messages.append(message)
        _ = touch(index, now: now)
        conversations[index].lastInteractionAt = now  // remise à zéro du timer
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
        _ = touch(index)
        sortAndSave()
        Task { await push() }
    }

    func togglePin(_ id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].pinned.toggle()
        _ = touch(index)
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
        _ = touch(index)
        sortAndSave()
        Task { await push() }
    }

    func rename(_ id: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = clean
        conversations[index].autoTitleDone = true
        _ = touch(index)
        save()
        Task { await push() }
    }

    /// Modifie un message utilisateur (édition) et met à jour le timer.
    func editMessage(conversationId: String, messageId: UUID, newText: String) {
        guard let cIndex = conversations.firstIndex(where: { $0.id == conversationId }),
              let mIndex = conversations[cIndex].messages.firstIndex(where: { $0.id == messageId }),
              conversations[cIndex].messages[mIndex].role == .user else { return }
        let now = Date()
        conversations[cIndex].messages[mIndex].text = newText
        conversations[cIndex].messages[mIndex].edited = true
        _ = touch(cIndex, now: now)
        conversations[cIndex].lastInteractionAt = now
        sortAndSave()
        Task { await push() }
    }

    /// Modifie un message et retire tout ce qui suit en une seule mutation :
    /// une seule sauvegarde et un seul envoi au serveur, pour qu'aucun état
    /// intermédiaire (ancienne version ou ancienne réponse) ne parte. Renvoie
    /// l'historique à jour à transmettre à l'IA, ou nil si le message est introuvable.
    func applyEditAndResend(conversationId: String, messageId: UUID, newText: String) -> [DisplayMessage]? {
        guard let cIndex = conversations.firstIndex(where: { $0.id == conversationId }),
              let mIndex = conversations[cIndex].messages.firstIndex(where: { $0.id == messageId }),
              conversations[cIndex].messages[mIndex].role == .user else { return nil }
        let now = Date()
        conversations[cIndex].messages[mIndex].text = newText
        conversations[cIndex].messages[mIndex].edited = true
        if conversations[cIndex].messages.count > mIndex + 1 {
            conversations[cIndex].messages.removeSubrange((mIndex + 1)...)
        }
        _ = touch(cIndex, now: now)
        conversations[cIndex].lastInteractionAt = now
        let history = conversations[cIndex].messages
        sortAndSave()
        Task { await push() }
        return history
    }

    /// Remplace le texte d'une réponse existante (régénération ciblée) sans
    /// toucher aux autres messages.
    func replaceAssistant(_ messageId: UUID, in id: String, text: String, activities: [ActivityLine]?, thinking: String? = nil, thinkingSeconds: Double? = nil, segments: [MessageSegment]? = nil) {
        guard let cIndex = conversations.firstIndex(where: { $0.id == id }),
              let mIndex = conversations[cIndex].messages.firstIndex(where: { $0.id == messageId }),
              conversations[cIndex].messages[mIndex].role == .assistant else { return }
        conversations[cIndex].messages[mIndex].text = text
        conversations[cIndex].messages[mIndex].activities = activities
        conversations[cIndex].messages[mIndex].thinking = thinking
        conversations[cIndex].messages[mIndex].thinkingSeconds = thinkingSeconds
        conversations[cIndex].messages[mIndex].segments = segments
        let now = Date()
        _ = touch(cIndex, now: now)
        conversations[cIndex].lastInteractionAt = now
        sortAndSave()
        Task { await push() }
    }

    /// Supprime une ou plusieurs conversations : elles partent dans la corbeille
    /// pendant 30 jours (`deletedAt`), avec leurs messages pour pouvoir être
    /// restaurées. Masquées immédiatement de l'UI via `visible` et propagées au serveur.
    /// Si une génération est en cours, on demande son arrêt côté serveur.
    func delete(_ ids: Set<String>, cancelGenerations: [String] = []) {
        guard !ids.isEmpty else { return }
        let now = Date()
        var changed = false
        for index in conversations.indices
        where ids.contains(conversations[index].id) && !conversations[index].deleted {
            conversations[index].deleted = true
            conversations[index].deletedAt = now
            // Les messages sont conservés pour la restauration ; `deletedAt`
            // fixe le début des 30 jours de conservation.
            _ = touch(index, now: now)
            changed = true
        }
        guard changed else { return }
        save()
        Task { await push() }

        // Annuler les générations en cours pour ces conversations
        for convId in ids {
            Task { await cancelGenerationForConversation(convId) }
        }
    }

    func delete(_ id: String) { delete([id]) }

    /// Supprime définitivement une conversation de la corbeille.
    func deleteForever(_ id: String) {
        conversations.removeAll { $0.id == id && $0.deleted }
        save()
    }

    /// Sort une conversation de la corbeille : elle redevient visible avec ses messages.
    func restore(_ id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }),
              conversations[index].deleted else { return }
        conversations[index].deleted = false
        conversations[index].deletedAt = nil
        _ = touch(index)
        sortAndSave()
        Haptics.play(.success)
        Task { await push() }
    }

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

    /// Supprime les messages qui suivent un index (utilisé quand on renvoie un message édité).
    func truncate(_ id: String, after messageIndex: Int) {
        guard let index = conversations.firstIndex(where: { $0.id == id }),
              conversations[index].messages.count > messageIndex + 1 else { return }
        conversations[index].messages.removeSubrange((messageIndex + 1)...)
        _ = touch(index)
        sortAndSave()
        Task { await push() }
    }

    func toggleLock(_ id: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].locked.toggle()
        _ = touch(index)
        sortAndSave()
        Task { await push() }
    }

    /// Fusion d'une sauvegarde : pour chaque conversation, la version la plus récente gagne.
    func mergeBackup(conversations incoming: [Conversation], projects incomingProjects: [Project]) {
        var byId = Dictionary(uniqueKeysWithValues: conversations.map { ($0.id, $0) })
        for remote in incoming {
            if let local = byId[remote.id] {
                if remote.updatedAt > local.updatedAt { byId[remote.id] = remote }
            } else {
                byId[remote.id] = remote
            }
        }
        conversations = Self.ordered(Self.purged(Array(byId.values)))
        var projectById = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        for project in incomingProjects where projectById[project.id] == nil {
            projectById[project.id] = project
        }
        projects = Array(projectById.values).sorted { $0.createdAt > $1.createdAt }
        save()
        saveProjects()
        Task { await push(); await pushProjects() }
    }

    // MARK: - Projets

    func createProject(name: String) {
        let project = Project(name: name)
        projects.append(project)
        saveProjects()
        Task { await pushProjects() }
    }

    /// Supprime un projet. Selon le réglage, ses conversations sont aussi supprimées,
    /// ou gardées dans la liste principale.
    func deleteProject(_ id: String) {
        let deleteChats = UserDefaults.standard.bool(forKey: AppSettings.deleteChatsWithProjectKey)
        if deleteChats {
            let chatIds = Set(conversations.filter { $0.projectId == id }.map(\.id))
            delete(chatIds)
        } else {
            for index in conversations.indices where conversations[index].projectId == id {
                conversations[index].projectId = nil
                _ = touch(index)
            }
        }
        projects.removeAll { $0.id == id }
        save()
        saveProjects()
        Task {
            // Les conversations sont envoyées avant de supprimer le projet côté serveur.
            await push()
            try? await client().deleteProject(id)
            await pullProjects()
        }
    }

    /// Vide les données locales (changement ou déconnexion de compte) : aucune donnée
    /// d'un autre compte ne reste sur l'appareil.
    func clearLocal() {
        conversations = []
        projects = []
        save()
        saveProjects()
    }

    func addConversations(_ conversationIds: [String], to projectId: String) {
        for cid in conversationIds {
            if let index = conversations.firstIndex(where: { $0.id == cid }) {
                conversations[index].projectId = projectId
                _ = touch(index)
            }
        }
        sortAndSave()
        Task { await push() }
    }

    func removeConversationFromProject(_ conversationId: String) {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }) else { return }
        conversations[index].projectId = nil
        _ = touch(index)
        sortAndSave()
        Task { await push() }
    }

    func toggleProjectShared(_ id: String) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].isShared.toggle()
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

    /// Exécute une action de compte (membres, rôles) puis relit les projets du serveur.
    private func accountAction(_ work: @escaping (SyntaxServerClient) async throws -> Void) {
        Task {
            do {
                try await work(client())
                await pullProjects()
            } catch {
                ToastCenter.shared.show(.error, error.localizedDescription)
            }
        }
    }

    func removeMember(_ userId: String, from projectId: String) {
        accountAction { try await $0.removeMember(projectId: projectId, userId: userId) }
    }

    func banMember(_ userId: String, from projectId: String) {
        accountAction { try await $0.banMember(projectId: projectId, userId: userId) }
    }

    func setMemberRole(_ userId: String, in projectId: String, role: String) {
        accountAction { try await $0.setMemberRole(projectId: projectId, userId: userId, role: role) }
    }

    func createInvitation(projectId: String, role: String, hours: Double = 72) async throws -> String {
        try await client().createInvitation(projectId: projectId, role: role, hours: hours)
    }

    /// Rejoindre un projet avec un code d'invitation, puis relire les données.
    func acceptInvitation(code: String) async throws {
        try await client().acceptInvitation(code: code)
        await pull()
    }

    func pushNow() async {
        await push()
    }

    /// Lien public en lecture seule pour une conversation (la conversation est envoyée avant).
    func createShareLink(_ conversationId: String) async throws -> URL {
        let path = try await client().createShareLink(conversationId: conversationId)
        guard let url = URL(string: ServerCredentials.baseURL + path) else { throw SyntaxServerError.badURL }
        return url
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
            await pullProjects()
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
                // Strictement plus récent : à date égale, l'état local (dernière
                // mutation édited/tronquée) n'est jamais écrasé par un ancien état serveur.
                if remoteConv.updatedAt > local.updatedAt {
                    byId[remoteConv.id] = remoteConv
                }
            } else {
                byId[remoteConv.id] = remoteConv
            }
        }
        conversations = Self.ordered(Self.purged(Array(byId.values)))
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
        let live = Self.purged(decoded)
        conversations = Self.ordered(live)
        if live.count != decoded.count { save() }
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
            let remote = try await client().putProjects(projects)
            applyServerProjects(remote)
        } catch {
            // Hors ligne : les projets restent locaux et seront renvoyés plus tard.
        }
    }

    /// Relit les projets du serveur (membres, rôles, partages faits par d'autres).
    func pullProjects() async {
        guard ServerCredentials.isConfigured else { return }
        if let remote = try? await client().fetchProjects() {
            applyServerProjects(remote)
        }
    }

    /// Le serveur fait foi pour les membres et les rôles. Les projets jamais envoyés
    /// (créés hors ligne) sont gardés pour être renvoyés.
    private func applyServerProjects(_ remote: [Project]) {
        let remoteIds = Set(remote.map(\.id))
        let unsent = projects.filter { !remoteIds.contains($0.id) && $0.ownerId == "local-user" }
        projects = remote + unsent
        saveProjects()
    }
}
