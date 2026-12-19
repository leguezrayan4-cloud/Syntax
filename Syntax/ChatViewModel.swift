import SwiftUI
import Foundation

struct Message: Identifiable {
    let id = UUID()
    let role: String            // "user" ou "assistant"
    var text: String
    var reasoning: String = ""
    var reasoningDone = true
    var reasoningExpanded = false
    var activities: [String] = []
    var queued = false          // message en attente réseau (uniquement si l'appareil est vraiment hors ligne)
}

struct Outgoing {
    let bubbleID: UUID
    let text: String
}

/// Filtre défensif côté app : si un contenu contient encore des balises de réflexion,
/// elles sont dirigées vers la réflexion et jamais affichées dans la réponse.
private struct ThinkingTagFilter {
    private var inThink = false
    private var pending: [Character] = []
    private let openTag: [Character] = ["\u{3C}", "t", "h", "i", "n", "k", "\u{3E}"]
    private let closeTag: [Character] = ["\u{3C}", "/", "t", "h", "i", "n", "k", "\u{3E}"]
    /// Vrai dès qu'une balise d'ouverture a été vue : sinon une fermeture seule ferme une réflexion implicite.
    private var sawOpen = false

    mutating func feed(_ chunk: String, reasoning: inout String, answer: inout String) {
        pending.append(contentsOf: chunk)
        while true {
            // Réflexion sans balise d'ouverture : le modèle n'écrit que « </think> ».
            if !inThink && !sawOpen, let close = firstIndex(of: closeTag),
               close < (firstIndex(of: openTag) ?? Int.max) {
                reasoning += String(pending[..<close])
                pending.removeFirst(close + closeTag.count)
                continue
            }
            let tag = inThink ? closeTag : openTag
            if let idx = firstIndex(of: tag) {
                let before = String(pending[..<idx])
                if inThink { reasoning += before } else { answer += before }
                pending.removeFirst(idx + tag.count)
                if !inThink { sawOpen = true }
                inThink.toggle()
                continue
            }
            let keep = partialSuffixLength(of: tag)
            let emitCount = pending.count - keep
            if emitCount > 0 {
                let head = String(pending.prefix(emitCount))
                if inThink { reasoning += head } else { answer += head }
                pending.removeFirst(emitCount)
            }
            break
        }
    }

    mutating func flush(reasoning: inout String, answer: inout String) {
        guard !pending.isEmpty else { return }
        let rest = String(pending)
        if inThink { reasoning += rest } else { answer += rest }
        pending = []
    }

    private func firstIndex(of tag: [Character]) -> Int? {
        guard !tag.isEmpty, pending.count >= tag.count else { return nil }
        let limit = pending.count - tag.count
        for i in 0...limit where Array(pending[i..<(i + tag.count)]) == tag { return i }
        return nil
    }

    private func partialSuffixLength(of tag: [Character]) -> Int {
        guard !pending.isEmpty else { return 0 }
        let maxLen = min(tag.count - 1, pending.count)
        guard maxLen > 0 else { return 0 }
        for len in stride(from: maxLen, through: 1, by: -1) {
            if Array(pending.suffix(len)) == Array(tag.prefix(len)) { return len }
        }
        return 0
    }
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var input = ""
    @Published var isWriting = false
    @Published var errorText: String?
    @Published var conversations: [ServerConversation] = []
    @Published var projects: [ServerProject] = []
    @Published var currentID: String? {
        didSet {
            if let id = currentID { UserDefaults.standard.set(id, forKey: Self.lastChatKey) }
        }
    }
    @Published var currentTitle: String?
    /// Projet attribué au chat courant (sert aussi pour un nouveau chat pas encore enregistré).
    @Published var activeProjectID: String?
    @Published var queue: [Outgoing] = []
    /// Identifiant de la réponse en cours de streaming (pour le curseur et l'auto-scroll).
    @Published var streamingID: UUID?

    private var draining = false
    private var stopRequested = false
    /// Tâche réseau en cours (pour pouvoir arrêter la génération).
    private var activeTask: URLSessionTask?
    /// Identifiant de la génération côté serveur (pour l'arrêter ou la reprendre).
    private var activeJobID: String?
    private static let lastChatKey = "lastChatID"
    private var restoredOnLaunch = false
    private let networkCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .dnsLookupFailed, .cannotFindHost, .cannotConnectToHost,
        .dataNotAllowed, .internationalRoamingOff,
    ]

    // MARK: - Lecture de l'état courant

    var currentConversation: ServerConversation? {
        guard let id = currentID else { return nil }
        return conversations.first { $0.id == id }
    }

    var displayTitle: String {
        if let currentConversation, !currentConversation.title.isEmpty { return currentConversation.title }
        if let currentTitle, !currentTitle.isEmpty { return currentTitle }
        return "Nouvelle conversation"
    }

    var currentIsPinned: Bool { currentConversation?.pinned ?? false }
    var currentIsLocked: Bool { currentConversation?.locked ?? false }

    /// Lecture seule : chat d'un projet partagé où tu es lecteur (ou projet choisi en lecture seule).
    var currentIsReadOnly: Bool {
        if let c = currentConversation { return c.readOnly }
        if let pid = currentProjectID, projects.first(where: { $0.id == pid })?.role == "reader" { return true }
        return false
    }
    var canManageCurrent: Bool { currentID != nil && !messages.isEmpty }

    var currentProjectID: String? {
        if let currentConversation { return currentConversation.projectId }
        return activeProjectID
    }

    func projectName(_ id: String?) -> String? {
        guard let id else { return nil }
        return projects.first { $0.id == id }?.name
    }

    func conversationCount(in project: ServerProject) -> Int {
        conversations.filter { $0.projectId == project.id }.count
    }

    // MARK: - Chargement (silencieux pour l'actualisation en arrière-plan)

    func refreshAll(silent: Bool = true) async {
        await loadList(silent: silent)
        await loadProjects(silent: silent)
    }

    func loadList(silent: Bool = false) async {
        do {
            let r = try await API.send(ConversationList.self, "GET", "api/conversations")
            if conversations != r.conversations { conversations = r.conversations }
            if let id = currentID, let c = conversations.first(where: { $0.id == id }) {
                if currentTitle != c.title { currentTitle = c.title }
            }
        } catch {
            if !silent { errorText = error.localizedDescription }
        }
    }

    func loadProjects(silent: Bool = false) async {
        do {
            let r = try await API.send(ProjectsReply.self, "GET", "api/projects")
            if projects != r.projects { projects = r.projects }
        } catch {
            if !silent { errorText = error.localizedDescription }
        }
    }

    // MARK: - Conversations

    func newChat(projectID: String? = nil) {
        guard !isWriting else { return }
        currentID = nil
        currentTitle = nil
        activeProjectID = projectID
        messages = []
        queue = []
        errorText = nil
    }

    func open(_ c: ServerConversation) async {
        guard !isWriting else { return }
        do {
            let d = try await API.send(ServerConversationDetail.self, "GET", "api/conversations/\(c.id)")
            currentID = d.id
            currentTitle = d.title ?? c.title
            activeProjectID = d.projectId ?? c.projectId
            messages = d.messages.map { Message(role: $0.role, text: $0.content, reasoning: $0.reasoning ?? "") }
            queue = []
            errorText = nil
            await resumeIfRunning()
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
    }

    func rename(_ c: ServerConversation, to title: String) async {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["title": clean])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].title = r.title ?? clean
            }
            if currentID == c.id { currentTitle = r.title ?? clean }
            ToastCenter.shared.show(.success, "Conversation renommée")
            Haptics.play(.success)
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func renameCurrent(to title: String) async {
        guard let c = currentConversation else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await rename(c, to: title)
    }

    func togglePin(_ c: ServerConversation) async {
        let wanted = !c.pinned
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["pinned": wanted])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].pinned = r.pinned ?? wanted
            }
            Haptics.play(.navigation)
            ToastCenter.shared.show(.success, wanted ? "Conversation épinglée" : "Conversation désépinglée")
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func togglePinCurrent() async {
        guard let c = currentConversation else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await togglePin(c)
    }

    func setLocked(_ c: ServerConversation, locked: Bool) async {
        do {
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["locked": locked])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].locked = r.locked ?? locked
            }
            Haptics.play(.success)
            ToastCenter.shared.show(.success, locked ? "Conversation verrouillée" : "Conversation déverrouillée")
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func setCurrentLocked(_ locked: Bool) async {
        guard let id = currentID else { return }
        if currentConversation == nil { await loadList(silent: true) }
        guard let c = conversations.first(where: { $0.id == id }) else {
            ToastCenter.shared.show(.info, "Envoie d'abord un message pour enregistrer la conversation.")
            return
        }
        await setLocked(c, locked: locked)
    }

    func toggleLockCurrent() async {
        let locked = currentIsLocked
        if locked {
            // Enlever un verrou demande Face ID.
            guard await ChatLock.authenticate() else { return }
            await setCurrentLocked(false)
        } else {
            await setCurrentLocked(true)
        }
    }

    func delete(_ c: ServerConversation) async {
        if currentID == c.id && !queue.isEmpty {
            errorText = "Impossible de supprimer ce chat : un message est en attente."
            Haptics.play(.error)
            return
        }
        if currentID == c.id && isWriting { stopGeneration() }
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/conversations/\(c.id)")
            if currentID == c.id { newChat() }
            ToastCenter.shared.show(.success, "Conversation supprimée")
            Haptics.play(.success)
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func deleteCurrent() async {
        guard let id = currentID else { return }
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/conversations/\(id)")
            newChat()
            ToastCenter.shared.show(.success, "Conversation supprimée")
            Haptics.play(.success)
        } catch {
            errorText = error.localizedDescription
            Haptics.play(.error)
        }
        await loadList(silent: true)
    }

    func exportText() -> String {
        messages.filter { !$0.text.isEmpty }
            .map { ($0.role == "user" ? "Toi : " : "Syntax : ") + $0.text }
            .joined(separator: "\n\n")
    }

    // MARK: - Projets

    @discardableResult
    func createProject(name: String) async -> ServerProject? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        do {
            let r = try await API.send(ProjectReply.self, "POST", "api/projects", body: ["name": clean])
            if let list = r.projects {
                projects = list
            } else {
                projects.removeAll { $0.id == r.project.id }
                projects.insert(r.project, at: 0)
            }
            ToastCenter.shared.show(.success, "Projet créé")
            Haptics.play(.success)
            return r.project
        } catch {
            errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
            return nil
        }
    }

    func createProjectAndAddCurrent(name: String) async {
        if let project = await createProject(name: name) {
            await setCurrentProject(project.id)
        }
    }

    func renameProject(_ project: ServerProject, to name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            let r = try await API.send(ProjectReply.self, "PATCH", "api/projects/\(project.id)", body: ["name": clean])
            if let list = r.projects {
                projects = list
            } else if let i = projects.firstIndex(where: { $0.id == project.id }) {
                projects[i].name = r.project.name
            }
            ToastCenter.shared.show(.success, "Projet renommé")
            Haptics.play(.success)
        } catch {
            errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await loadProjects(silent: true)
    }

    func deleteProject(_ project: ServerProject) async {
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/projects/\(project.id)")
            if activeProjectID == project.id { activeProjectID = nil }
            ToastCenter.shared.show(.success, "Projet supprimé · conversations conservées")
            Haptics.play(.success)
        } catch {
            errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await refreshAll(silent: true)
    }

    /// Place une conversation dans un projet (ou l'en retire si `project` est nil).
    func moveConversation(_ c: ServerConversation, to project: ServerProject?) async {
        do {
            let projectValue: Any
            if let projectID = project?.id {
                projectValue = projectID
            } else {
                projectValue = NSNull()
            }
            let r = try await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)",
                                       body: ["projectId": projectValue])
            if let i = conversations.firstIndex(where: { $0.id == c.id }) {
                conversations[i].projectId = r.projectId
            }
            if currentID == c.id { activeProjectID = r.projectId }
            Haptics.play(.success)
            if let project {
                ToastCenter.shared.show(.success, "Ajoutée au projet « \(project.name) »")
            } else {
                ToastCenter.shared.show(.info, "Retirée du projet")
            }
        } catch {
            errorText = error.localizedDescription
            ToastCenter.shared.show(.error, error.localizedDescription)
            Haptics.play(.error)
        }
        await loadList(silent: true)
        await loadProjects(silent: true)
    }

    /// Attribue le chat courant à un projet. Si la conversation est déjà enregistrée, on la déplace ;
    /// sinon le projet sera envoyé avec le prochain message.
    func setCurrentProject(_ projectID: String?) async {
        if let c = currentConversation {
            let project = projects.first { $0.id == projectID }
            await moveConversation(c, to: project)
        } else {
            activeProjectID = projectID
            if let projectID, let p = projects.first(where: { $0.id == projectID }) {
                ToastCenter.shared.show(.success, "Ce chat sera ajouté au projet « \(p.name) »")
            } else if projectID == nil {
                ToastCenter.shared.show(.info, "Retiré du projet")
            }
            Haptics.play(.navigation)
        }
    }

    // MARK: - Envoi avec file d'attente hors-ligne

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stopRequested = false
        input = ""
        errorText = nil
        if currentID == nil { currentID = UUID().uuidString.lowercased() }
        let bubble = Message(role: "user", text: text, queued: true)
        messages.append(bubble)
        queue.append(Outgoing(bubbleID: bubble.id, text: text))
        Task { await drain() }
    }

    /// Envoie les messages en attente, dans l'ordre. S'arrête si l'appareil est hors ligne.
    func drain(force: Bool = false) async {
        guard !draining, force || !stopRequested else { return }
        draining = true
        var stoppedOffline = false
        while !queue.isEmpty {
            let next = queue.removeFirst()
            isWriting = true
            let ok = await stream(next)
            if stopRequested { break }
            if !ok {
                stoppedOffline = true
                if messages.contains(where: { $0.id == next.bubbleID }), !queue.contains(where: { $0.bubbleID == next.bubbleID }) {
                    queue.insert(next, at: 0)
                }
                // Tous les messages restants sont réellement en attente (même style pointillé).
                for pending in queue {
                    if let ui = messages.firstIndex(where: { $0.id == pending.bubbleID }) {
                        messages[ui].queued = true
                    }
                }
                break
            }
        }
        draining = false
        isWriting = false
        await loadList(silent: true)
        // Un message a pu être mis en file pendant le rechargement de la liste.
        // En cas d'arrêt hors ligne, on attend le prochain réveil / envoi (pas de boucle immédiate).
        if !stoppedOffline && !queue.isEmpty && !draining {
            await drain()
        }
    }

    /// Arrête la génération en cours. Le texte déjà reçu est conservé.
    func stopGeneration() {
        stopRequested = true
        activeTask?.cancel()
        // Le serveur continue la génération tant qu'on ne l'annule pas explicitement.
        if let jid = activeJobID {
            Task { _ = try? await API.send(OKReply.self, "POST", "api/jobs/\(jid)/cancel") }
        }
    }

    /// Reprend l'affichage d'une génération encore en cours côté serveur (après fermeture de l'app).
    func resumeIfRunning() async {
        guard let cid = currentID, !isWriting else { return }
        guard let active = try? await API.send(ActiveJobReply.self, "GET", "api/jobs/active",
                                               query: "conversationId=\(cid)"),
              let jid = active.jobId else { return }

        // La réponse interrompue (partielle) est remplacée par la reprise, qui rejoue tout depuis le début :
        // on évite ainsi deux bulles pour une seule réponse.
        if let last = messages.last, last.role == "assistant" { messages.removeLast() }

        let placeholder = Message(role: "assistant", text: "")
        let aID = placeholder.id
        messages.append(placeholder)
        streamingID = aID
        isWriting = true
        activeJobID = jid
        stopRequested = false
        defer { isWriting = false; streamingID = nil; activeJobID = nil; activeTask = nil }

        var filter = ThinkingTagFilter()
        func index() -> Int? { messages.firstIndex { $0.id == aID } }
        do {
            let req = try API.request("GET", "api/jobs/\(jid)/stream", timeout: 600, query: "from=0")
            let (bytes, _) = try await URLSession.shared.bytes(for: req)
            activeTask = bytes.task
            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let i = index() else { continue }
                if let piece = obj["r"] as? String {
                    messages[i].reasoning += piece
                    messages[i].reasoningDone = false
                }
                if let piece = obj["t"] as? String {
                    var nr = messages[i].reasoning
                    var nt = messages[i].text
                    filter.feed(piece, reasoning: &nr, answer: &nt)
                    messages[i].reasoning = nr
                    messages[i].text = nt
                    messages[i].reasoningDone = true
                }
                if let a = obj["a"] as? String { messages[i].activities.append(a) }
                if let title = obj["title"] as? String, !title.isEmpty { currentTitle = title }
                if let err = obj["error"] as? String { errorText = err }
                if obj["done"] as? Bool == true { break }
            }
        } catch {
            // Réseau coupé : la génération reste sur le serveur, on la reprendra au prochain retour.
        }
        if let i = index() {
            var nr = messages[i].reasoning
            var nt = messages[i].text
            filter.flush(reasoning: &nr, answer: &nt)
            messages[i].reasoning = nr
            messages[i].text = nt
            messages[i].reasoningDone = true
            if nt.isEmpty && nr.isEmpty { messages.remove(at: i) }
        }
        await loadList(silent: true)
    }

    /// Au lancement : ouvre le dernier chat, si l'option est activée (activée par défaut).
    func restoreLastChatIfNeeded() async {
        guard !restoredOnLaunch else { return }
        restoredOnLaunch = true
        let enabled = UserDefaults.standard.object(forKey: AppSettings.openLastChatKey) as? Bool ?? true
        guard enabled, !UserDefaults.standard.bool(forKey: "pendingNewChat"), currentID == nil, messages.isEmpty,
              let last = UserDefaults.standard.string(forKey: Self.lastChatKey),
              let c = conversations.first(where: { $0.id == last }) else { return }
        await open(c)
    }

    /// Supprime les messages en attente (et leurs bulles).
    func clearQueue() {
        let ids = Set(queue.map { $0.bubbleID })
        messages.removeAll { ids.contains($0.id) }
        queue = []
        errorText = nil
    }

    /// Réessaie la dernière réponse (ou renvoie le dernier message si la réponse n'a pas pu être créée).
    func retryLast() async {
        guard !isWriting, !draining else { return }
        guard let last = messages.last else { return }
        if last.role == "assistant" {
            await retry(messageID: last.id)
        } else if last.role == "user" {
            if let i = messages.indices.last {
                messages[i].queued = true
                queue = messages.enumerated()
                    .filter { $0.element.role == "user" && $0.element.queued && $0.offset <= i }
                    .map { Outgoing(bubbleID: $0.element.id, text: $0.element.text) }
            }
            errorText = nil
            await drain()
        }
    }

    /// Réessaie une réponse de l'IA : retire cette réponse (et la suite) puis relance la génération.
    func retry(messageID: UUID) async {
        guard !isWriting, !draining else { return }
        guard let aIndex = messages.firstIndex(where: { $0.id == messageID && $0.role == "assistant" }),
              let uIndex = messages[..<aIndex].lastIndex(where: { $0.role == "user" }) else { return }
        messages.removeSubrange(aIndex...)
        messages[uIndex].queued = true
        queue = messages.filter { $0.role == "user" && $0.queued }
            .map { Outgoing(bubbleID: $0.id, text: $0.text) }
        errorText = nil
        Haptics.play(.navigation)
        await drain()
    }

    /// Modifie un message de l'utilisateur puis renvoie la conversation à partir de ce message.
    func editAndResend(messageID: UUID, text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isWriting, !draining,
              let uIndex = messages.firstIndex(where: { $0.id == messageID && $0.role == "user" }) else { return }
        messages[uIndex].text = clean
        messages[uIndex].queued = true
        if uIndex + 1 < messages.count { messages.removeSubrange((uIndex + 1)...) }
        queue = messages.filter { $0.role == "user" && $0.queued }
            .map { Outgoing(bubbleID: $0.id, text: $0.text) }
        errorText = nil
        Haptics.play(.navigation)
        await drain()
    }

    // MARK: - Génération en streaming

    private func stream(_ item: Outgoing) async -> Bool {
        guard let uIndex = messages.firstIndex(where: { $0.id == item.bubbleID }) else { return true }
        messages[uIndex].queued = false
        defer { activeTask = nil; activeJobID = nil }

        let history: [[String: String]] = messages[0...uIndex]
            .filter { !$0.text.isEmpty && ($0.role == "user" || $0.role == "assistant") }
            .map { ["role": $0.role, "content": $0.text] }

        let placeholder = Message(role: "assistant", text: "")
        let aID = placeholder.id
        messages.insert(placeholder, at: uIndex + 1)
        streamingID = aID
        defer { if streamingID == aID { streamingID = nil } }
        func index() -> Int? { messages.firstIndex { $0.id == aID } }

        var serverReached = false
        var serverAcked = false
        var gotData = false
        var sawDone = false
        var shouldReloadList = false
        var filter = ThinkingTagFilter()

        do {
            var body: [String: Any] = ["messages": history]
            if let c = currentID { body["conversationId"] = c }
            if let p = currentProjectID { body["projectId"] = p }
            let req = try API.request("POST", "api/chat", body: body, timeout: 300)
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            activeTask = bytes.task
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                throw APIError(message: "Le serveur a refusé la requête (\(status)).")
            }
            serverReached = true

            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                guard let i = index() else { break }

                if obj["ack"] as? Bool == true || obj["conversationId"] != nil {
                    serverAcked = true
                    if let jid = obj["jobId"] as? String { activeJobID = jid }
                    if let cid = obj["conversationId"] as? String { currentID = cid }
                }
                if let r = obj["r"] as? String, !r.isEmpty {
                    messages[i].reasoning += r
                    messages[i].reasoningDone = false
                    gotData = true
                }
                if let t = obj["t"] as? String, !t.isEmpty {
                    var newReasoning = messages[i].reasoning
                    var newText = messages[i].text
                    filter.feed(t, reasoning: &newReasoning, answer: &newText)
                    messages[i].reasoning = newReasoning
                    messages[i].text = newText
                    messages[i].reasoningDone = true
                    gotData = true
                }
                if let a = obj["a"] as? String {
                    messages[i].activities.append(a)
                    gotData = true
                }
                if let title = obj["title"] as? String, !title.isEmpty {
                    currentTitle = title
                    shouldReloadList = true
                }
                if let err = obj["error"] as? String { throw APIError(message: err) }
                if obj["done"] as? Bool == true { sawDone = true }
            }

            if let i = index() {
                var newReasoning = messages[i].reasoning
                var newText = messages[i].text
                filter.flush(reasoning: &newReasoning, answer: &newText)
                messages[i].reasoning = newReasoning
                messages[i].text = newText
                messages[i].reasoningDone = true
                if messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                    messages.remove(at: i)
                }
            }
            if shouldReloadList || sawDone { await loadList(silent: true) }
            return true
        } catch where stopRequested {
            // Arrêt demandé : on garde ce qui a déjà été écrit, sans message d'erreur.
            if let i = index() {
                var r = messages[i].reasoning
                var t = messages[i].text
                filter.flush(reasoning: &r, answer: &t)
                messages[i].reasoning = r
                messages[i].text = t
                messages[i].reasoningDone = true
                if t.isEmpty && r.isEmpty { messages.remove(at: i) }
            }
            return true
        } catch let e as APIError {
            if let i = index(), messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                messages.remove(at: i)
            }
            errorText = e.localizedDescription
            Haptics.play(.error)
            return true
        } catch let e as URLError {
            let reachedServer = serverReached || serverAcked || gotData

            if reachedServer {
                // Le serveur a déjà reçu/répondu : jamais de faux « en attente ».
                // On tente de récupérer la réponse complète enregistrée côté serveur.
                if await recoverAssistantFromServer(assistantID: aID, userText: item.text) {
                    errorText = nil
                    if shouldReloadList || sawDone { await loadList(silent: true) }
                    return true
                }
                // La génération tourne toujours côté serveur : on garde le texte déjà reçu
                // et on la reprendra au retour dans l'app (pas d'erreur affichée).
                if activeJobID != nil {
                    errorText = nil
                    return true
                }
                if let i = index() {
                    var newReasoning = messages[i].reasoning
                    var newText = messages[i].text
                    filter.flush(reasoning: &newReasoning, answer: &newText)
                    messages[i].reasoning = newReasoning
                    messages[i].text = newText
                    messages[i].reasoningDone = true
                    if messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                        messages.remove(at: i)
                    }
                }
                errorText = "Connexion interrompue avant la fin de la réponse. Tu peux réessayer."
                Haptics.play(.warning)
                return true
            }

            if networkCodes.contains(e.code) {
                if let i = index(), messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                    messages.remove(at: i)
                }
                if let ui = messages.firstIndex(where: { $0.id == item.bubbleID }) {
                    messages[ui].queued = true
                }
                errorText = "Pas de connexion : ton message attend le retour du réseau."
                Haptics.play(.warning)
                return false
            }

            // Erreur ambiguë (timeout, connexion perdue avant les en-têtes) : le serveur a pu
            // traiter la requête. On vérifie côté serveur avant de conclure, et on ne marque
            // jamais le message « en attente » dans ce cas.
            if await recoverAssistantFromServer(assistantID: aID, userText: item.text) {
                errorText = nil
                return true
            }
            if let i = index(), messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                messages.remove(at: i)
            }
            errorText = e.code == .timedOut
                ? "Le serveur met trop de temps à répondre. Réessaie."
                : "Connexion interrompue. Vérifie ta connexion puis réessaie."
            Haptics.play(.warning)
            return true
        } catch {
            if let i = index(), messages[i].text.isEmpty && messages[i].reasoning.isEmpty {
                messages.remove(at: i)
            }
            errorText = error.localizedDescription
            Haptics.play(.error)
            return true
        }
    }

    /// Après une coupure réseau, relit la conversation côté serveur pour récupérer la réponse
    /// qui a pu être générée et enregistrée malgré la perte de connexion.
    private func recoverAssistantFromServer(assistantID: UUID, userText: String) async -> Bool {
        guard let cid = currentID else { return false }
        do {
            let d = try await API.send(ServerConversationDetail.self, "GET", "api/conversations/\(cid)")
            guard let ui = d.messages.lastIndex(where: { $0.role == "user" && $0.content == userText }),
                  ui + 1 < d.messages.count else { return false }
            let answer = d.messages[ui + 1]
            guard answer.role == "assistant",
                  !answer.content.isEmpty || !(answer.reasoning ?? "").isEmpty else { return false }
            guard let i = messages.firstIndex(where: { $0.id == assistantID }) else { return false }
            messages[i].text = answer.content
            messages[i].reasoning = answer.reasoning ?? ""
            messages[i].reasoningDone = true
            if let t = d.title, !t.isEmpty { currentTitle = t }
            await loadList(silent: true)
            return true
        } catch {
            return false
        }
    }
}
