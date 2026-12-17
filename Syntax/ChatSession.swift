import Foundation

// Discussion d'une conversation.
// La génération est faite par le serveur : l'app crée la génération, lit ses
// événements à partir d'un curseur, peut l'arrêter, et la reprend à la
// réouverture. Même si l'app est fermée, le serveur continue et la réponse
// est récupérée au prochain affichage de la conversation.
@MainActor
final class ChatSession: ObservableObject {
    @Published var busy = false
    @Published var errorText: String?
    @Published var quota: Quota?
    /// Messages programmés de cette conversation (rafraîchis par l'écran).
    @Published var scheduled: [ScheduledMessage] = []
    /// Texte affiché pendant la génération (libéré progressivement, cf. releaseText).
    @Published var draft = ""
    @Published var activity: String?
    /// Lignes d'activité de la génération en cours (pliables, avec sous-lignes).
    @Published var activities: [ActivityLine] = []
    /// Réflexion du modèle, en direct pendant la génération (ligne dépliable).
    @Published var thinking = ""
    private var generationStart: Date? = nil
    /// Morceaux de la réponse en cours, dans l'ordre (texte, activité, texte…).
    @Published var segments: [MessageSegment] = []
    /// Vrai après un morceau de texte : la prochaine activité doit démarrer une nouvelle ligne.
    private var forceNewActivity = false
    /// Vrai pour une étape sans outil : elle s'ajoute à la ligne en cours au lieu d'en créer une.
    private var mergeNextActivity = false

    /// Vrai si le dernier morceau est du texte : les étapes sans outil qui suivent sont du bruit.
    private var lastSegmentIsText: Bool {
        if case .text? = segments.last { return true }
        return false
    }
    /// Ferme le morceau de texte en cours : il devient un morceau à part.
    private func closeTextSegment() {
        draft += pendingText
        pendingText = ""
        guard !draft.isEmpty else { return }
        segments.append(.text(draft))
        draft = ""
        forceNewActivity = true
    }
    /// Dernier message reçu : il reçoit l'effet « réponse terminée » pendant quelques secondes.
    @Published var settledMessageId: UUID?
    /// Message assistant en cours de régénération : masqué jusqu'à la nouvelle réponse.
    @Published var replacingMessageId: UUID?

    private let conversationID: String
    private let store: ConversationStore
    private var currentID: String?
    private var pendingText = ""
    private var pump: Task<Void, Never>?

    private static let terminalStatuses: Set<String> = ["done", "cancelled", "failed", "interrupted"]
    private static let activeStatuses: Set<String> = ["queued", "running"]

    /// Libellés techniques côté serveur à ne jamais afficher à l'utilisateur.
    private static let hiddenActivityLabels: Set<String> = [
        "Demande reçue", "Connexion à Ollama", "Connexion à ollama",
        "Génération de la réponse", "Rédaction de la réponse",
        "Modèle sans outils, réponse directe"
    ]

    init(conversationID: String, store: ConversationStore) {
        self.conversationID = conversationID
        self.store = store
    }

    private func makeClient() -> SyntaxServerClient {
        let defaults = UserDefaults.standard
        let model = AIModel(rawValue: defaults.string(forKey: "aiModel") ?? "") ?? .free
        return SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: model
        )
    }

    /// Envoie un message : enregistrement local immédiat, puis création d'une
    /// génération côté serveur. En cas de coupure réseau, la requête complète
    /// est mise en file d'attente et rejouée automatiquement plus tard.
    func send(_ text: String, images: [Data] = [], files: [AttachedFile] = []) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!clean.isEmpty || !images.isEmpty || !files.isEmpty), !busy else { return }

        // Un message avec seulement une pièce jointe n'affiche pas de texte : la pièce est visible à part.
        let storedText = clean

        store.append(
            DisplayMessage(
                role: .user,
                text: storedText,
                images: images.isEmpty ? nil : images,
                files: files.isEmpty ? nil : files
            ),
            to: conversationID
        )
        replacingMessageId = nil
        await dispatch(history: history())
    }

    /// Régénère une réponse précise : la réponse actuelle reste affichée jusqu'à
    /// la nouvelle, puis est remplacée à sa place (les autres messages ne bougent pas).
    func regenerate(messageId: UUID) async {
        guard !busy, let conversation = store.conversation(conversationID),
              let index = conversation.messages.firstIndex(where: { $0.id == messageId }),
              conversation.messages[index].role == .assistant,
              index > 0 else { return }
        replacingMessageId = messageId
        // Historique = tout ce qui précède la réponse ciblée.
        await dispatch(history: Array(conversation.messages.prefix(index)))
    }

    private func history() -> [DisplayMessage] {
        store.conversation(conversationID)?.messages ?? []
    }

    private func dispatch(history: [DisplayMessage]) async {
        busy = true
        errorText = nil
        draft = ""
        pendingText = ""
        activity = nil
        activities = []
        thinking = ""
        segments = []
        forceNewActivity = false
        generationStart = Date()

        let client = makeClient()
        let requestId = UUID().uuidString
        let messages = PromptBuilder.messages(from: history)

        do {
            let created = try await client.createGeneration(
                requestId: requestId,
                conversationId: conversationID,
                messages: messages
            )
            if let newQuota = created.quota { quota = newQuota }
            currentID = created.id

            if Self.terminalStatuses.contains(created.status) {
                await finish(client, id: created.id, status: created.status, fallbackText: created.text)
            } else {
                await follow(client, id: created.id)
            }
        } catch let error as SyntaxServerError {
            let wasReplacing = replacingMessageId != nil
            busy = false
            currentID = nil
            replacingMessageId = nil
            if error.isTransient, !wasReplacing {
                OfflineQueue.shared.enqueue(
                    conversationId: conversationID,
                    requestId: requestId,
                    messages: messages
                )
                // Pas de message d'erreur figé : la barre affiche « Hors ligne » et le nombre de
                // messages en attente, qui disparaissent dès que le message est parti.
                ToastCenter.shared.show(.info, "Message mis en attente")
                Haptics.play(.warning)
            } else {
                handle(error)
            }
        } catch {
            busy = false
            currentID = nil
            replacingMessageId = nil
            handle(.network(error))
        }
    }

    /// Modifie un message utilisateur puis renvoie la conversation à l'IA :
    /// les réponses qui suivaient sont retirées et remplacées par une nouvelle.
    /// La modification et la troncature sont atomiques (une seule sauvegarde,
    /// un seul envoi au serveur) : l'ancienne version et ses réponses ne
    /// partent jamais.
    func editAndResend(messageId: UUID, text: String) async {
        guard !busy,
              let history = store.applyEditAndResend(
                conversationId: conversationID,
                messageId: messageId,
                newText: text
              ) else { return }
        replacingMessageId = nil
        await dispatch(history: history)
    }

    /// Reprend l'affichage d'une génération active, ou récupère la réponse
    /// d'une génération terminée pendant que l'app était fermée.
    func resumeIfNeeded() async {
        guard !busy else { return }
        let client = makeClient()

        await refreshQuota()

        guard let list = try? await client.generations(conversationId: conversationID),
              let latest = list.first else { return }

        if Self.activeStatuses.contains(latest.status) {
            busy = true
            errorText = nil
            draft = ""
            pendingText = ""
            activity = nil
            activities = []
            thinking = ""
            segments = []
            forceNewActivity = false
            generationStart = Date()
            currentID = latest.id
            recordActivity(label: "Reprise de la génération…",
                           detail: "Génération toujours active sur le serveur",
                           icon: "arrow.triangle.2.circlepath")
            await follow(client, id: latest.id)
            return
        }

        guard let conversation = store.conversation(conversationID),
              let last = conversation.messages.last,
              last.role == .user else { return }

        // Ne récupère que si la génération est plus récente que le message
        // local (sinon c'est une ancienne génération déjà traitée).
        if let raw = latest.createdAt, let created = Self.parseISO(raw), created < last.at {
            return
        }

        switch latest.status {
        case "done":
            if !latest.text.isEmpty {
                var recovered = ActivityLine(label: "Réponse récupérée…")
                recovered.subLines.append(ActivitySubLine(
                    label: "Terminée sur le serveur pendant que l'app était fermée",
                    icon: "arrow.down.circle"))
                saveAssistant(text: latest.text, activities: [recovered])
                Haptics.play(.success)
            }
            Task { [weak self] in await self?.generateTitleIfNeeded(client) }
        case "cancelled":
            let line = ActivityLine(label: "Génération annulée")
            saveAssistant(text: latest.text, activities: [line])
            if !latest.text.isEmpty {
                ToastCenter.shared.show(.info, "Réponse partielle récupérée")
            }
        case "interrupted":
            errorText = "Le serveur a redémarré pendant la génération. La réponse partielle est conservée."
            if !latest.text.isEmpty {
                saveAssistant(text: latest.text, activities: [])
            }
        case "failed":
            errorText = latest.error ?? "La génération a échoué."
        default:
            break
        }
    }

    /// Arrête la génération côté serveur. La réponse partielle est conservée.
    func stop() {
        guard let id = currentID else { return }
        recordActivity(label: "Arrêt demandé…", detail: "Annulation envoyée au serveur", icon: "stop.circle")
        let client = makeClient()
        Task { _ = try? await client.cancelGeneration(id: id) }
    }

    func refreshQuota() async {
        if let newQuota = try? await makeClient().quota() {
            quota = newQuota
        }
    }

    // MARK: - Messages programmés

    /// Relit les messages programmés du serveur (ceux de cette conversation).
    func loadScheduled() async {
        guard ServerCredentials.isConfigured else { return }
        if let items = try? await makeClient().scheduledMessages() {
            scheduled = items.filter { $0.conversationId == conversationID }
        }
    }

    /// Programme un message à une date/heure choisie (`mode = "at"`) ou juste
    /// après la fin de la réponse en cours (`mode = "after"`).
    @discardableResult
    func schedule(text: String, mode: String, sendAt: Date?) async throws -> ScheduledMessage {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = try await makeClient().scheduleMessage(
            conversationId: conversationID,
            text: clean,
            mode: mode,
            sendAt: mode == "at" ? sendAt : nil
        )
        scheduled.removeAll { $0.id == item.id }
        scheduled.insert(item, at: 0)
        return item
    }

    /// Annule un message programmé qui n'est pas encore parti.
    func cancelScheduled(_ id: String) async throws {
        let item = try await makeClient().cancelScheduled(id: id)
        if let index = scheduled.firstIndex(where: { $0.id == id }) {
            scheduled[index] = item
        } else {
            scheduled.insert(item, at: 0)
        }
    }

    // Lit les événements depuis le curseur jusqu'à un statut final.
    private func follow(_ client: SyntaxServerClient, id: String) async {
        defer {
            stopPump()
            busy = false
            currentID = nil
            activity = nil
            // Les activités restent visibles et sont sauvegardées avec la réponse.
        }

        var cursor = 0
        var failures = 0
        while true {
            do {
                let page = try await client.events(id: id, after: cursor)
                failures = 0
                errorText = nil
                for event in page.events {
                    cursor = max(cursor, event.seq)
                    switch event.type {
                    case "token":
                        enqueueText(event.data?.text ?? "")
                    case "activity":
                        let icon = event.data?.icon ?? ""
                        let isTool = icon == "wrench.and.screwdriver" || icon == "brain"
                        let before = activities.count
                        if isTool {
                            // Un outil : nouvelle ligne, à sa place dans la réponse (après le texte écrit avant).
                            closeTextSegment()
                            recordActivity(label: event.data?.label, detail: event.data?.detail, icon: icon)
                            forceNewActivity = false
                        } else if !lastSegmentIsText {
                            // Étape sans outil (réflexion, analyse…) : elle s'ajoute à la ligne en cours.
                            mergeNextActivity = true
                            recordActivity(label: event.data?.label, detail: event.data?.detail, icon: icon)
                            mergeNextActivity = false
                        }
                        // Sinon (étape sans outil après du texte) : bruit, on ne l'affiche pas.
                        if activities.count > before, let last = activities.last,
                           segments.last != .activity(last.id) {
                            segments.append(.activity(last.id))
                        }
                    case "thinking":
                        thinking += event.data?.text ?? ""
                    default:
                        break
                    }
                }
                if Self.terminalStatuses.contains(page.status) {
                    // Fin côté serveur : on arrête tout de suite l'affichage « en cours ».
                    stopPump()
                    busy = false
                    activity = nil
                    await finish(client, id: id, status: page.status, fallbackText: nil)
                    return
                }
            } catch {
                // Connexion perdue : la génération continue sur le serveur. On réessaie
                // avec un délai croissant (environ 2 minutes) avant d'abandonner ; sinon la
                // réponse n'apparaîtrait qu'à la prochaine ouverture de la conversation.
                failures += 1
                if failures > 40 {
                    errorText = "Connexion interrompue. La génération continue sur le serveur : rouvre la conversation pour récupérer la réponse."
                    return
                }
                errorText = "Connexion instable… nouvelle tentative."
                try? await Task.sleep(nanoseconds: UInt64(min(failures, 6)) * 1_000_000_000)
                continue
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    // MARK: - Cadence d'affichage du texte

    /// Ajoute le texte reçu à la file d'attente : il est affiché progressivement.
    private func enqueueText(_ text: String) {
        guard !text.isEmpty else { return }
        pendingText += text
        if pump == nil {
            pump = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    guard let self else { return }
                    self.releaseText()
                }
            }
        }
    }

    /// Libère une partie de la file. La cadence varie avec le retard accumulé :
    /// lent quand le texte arrive au compte-gouttes, plus rapide en cas de rafale.
    private func releaseText() {
        let backlog = pendingText.count
        guard backlog > 0 else { return }
        let step: Int
        if backlog > 200 {
            step = backlog / 8
        } else if backlog > 40 {
            step = 4
        } else {
            step = 2
        }
        let count = min(backlog, max(1, step))
        draft += String(pendingText.prefix(count))
        pendingText.removeFirst(count)
    }

    private func stopPump() {
        pump?.cancel()
        pump = nil
    }

    // Enregistre la réponse finale, source de vérité : le texte du serveur.
    private func finish(_ client: SyntaxServerClient, id: String, status: String, fallbackText: String?) async {
        stopPump()
        if status == "cancelled" {
            recordActivity(label: "Génération annulée", detail: nil)
        }

        let snapshot = try? await client.generation(id: id)
        // Texte déjà reçu pendant le streaming (partie affichée + partie encore en file).
        let streamed = draft + pendingText
        // Le texte du serveur fait foi, mais s'il est vide on garde ce qui a été reçu :
        // sinon la réponse disparaîtrait sans message.
        let text: String
        if let serverText = snapshot?.text, !serverText.isEmpty {
            text = serverText
        } else if let fallbackText, !fallbackText.isEmpty {
            text = fallbackText
        } else {
            text = streamed
        }
        closeTextSegment()
        let finalSegments = segments
        let lines = activities
        let reasoning = thinking
        let duration = generationStart.map { Date().timeIntervalSince($0) }
        thinking = ""
        draft = ""
        pendingText = ""

        if !text.isEmpty || status == "cancelled" {
            saveAssistant(text: text, activities: lines,
                          thinking: reasoning.isEmpty ? nil : reasoning, duration: duration,
                          segments: finalSegments)
        }

        switch status {
        case "done" where text.isEmpty:
            errorText = "L'IA n'a pas renvoyé de réponse. Réessaie ou utilise « Régénérer »."
            Haptics.play(.warning)
        case "done":
            Haptics.play(.success)
            ToastCenter.shared.show(.success, "Réponse reçue")
            Task { [weak self] in await self?.generateTitleIfNeeded(client) }
        case "cancelled":
            ToastCenter.shared.show(.info, "Génération arrêtée")
        case "interrupted":
            errorText = "Le serveur a redémarré pendant la génération. La réponse partielle est conservée."
            Haptics.play(.warning)
        default:
            handle(.server(500, snapshot?.error ?? "La génération a échoué."))
        }
    }

    /// Enregistre la réponse : remplace la réponse ciblée si c'est une régénération,
    /// sinon ajoute un nouveau message.
    private func saveAssistant(text: String, activities: [ActivityLine], thinking: String? = nil, duration: Double? = nil, segments: [MessageSegment]? = nil) {
        guard store.conversation(conversationID)?.deleted != true else { return }
        let lines: [ActivityLine]? = activities.isEmpty ? nil : activities

        if let target = replacingMessageId {
            replacingMessageId = nil
            // Une régénération qui ne donne rien ne doit pas effacer l'ancienne réponse.
            guard !text.isEmpty else { return }
            store.replaceAssistant(target, in: conversationID, text: text, activities: lines,
                                   thinking: thinking, thinkingSeconds: duration, segments: segments)
            markSettled(target)
            return
        }

        let last = store.conversation(conversationID)?.messages.last
        if last?.role == .assistant, last?.text == text { return }

        var message = DisplayMessage(role: .assistant, text: text, at: Date())
        message.activities = lines
        message.thinking = thinking
        message.thinkingSeconds = duration
        message.segments = segments
        store.append(message, to: conversationID)
        markSettled(message.id)
    }

    /// Effet « réponse terminée » : le message reste marqué quelques secondes.
    private func markSettled(_ id: UUID) {
        settledMessageId = id
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, self.settledMessageId == id else { return }
            self.settledMessageId = nil
        }
    }

    private func generateTitleIfNeeded(_ client: SyntaxServerClient) async {
        guard let conversation = store.conversation(conversationID),
              !conversation.autoTitleDone,
              conversation.messages.count >= 2 else { return }

        if let title = try? await client.generateTitle(messages: PromptBuilder.messages(for: conversation)) {
            store.applyAutoTitle(conversationID, title: title)
        }
    }

    /// Ajoute une étape d'activité. Une étape identique à la précédente est ignorée ;
    /// le détail devient une sous-ligne de l'étape en cours. « Calcul terminé » n'est pas
    /// une nouvelle étape : c'est la fin de « Calcul », donc une sous-ligne de celle-ci.
    private func recordActivity(label: String?, detail: String?, icon: String? = nil) {
        guard let label, !label.isEmpty, !Self.isHidden(label) else { return }

        if let base = Self.finishedBase(of: label) {
            if let index = activities.lastIndex(where: { Self.normalized($0.label) == base }) {
                if activities[index].subLines.last?.label != label {
                    let failed = label.lowercased().hasSuffix("échoué")
                    activities[index].subLines.append(
                        ActivitySubLine(label: label, icon: failed ? "xmark.circle" : "checkmark.circle")
                    )
                }
                return
            }
            // Aucune étape correspondante : on ne l'affiche pas comme étape à part.
            return
        }

        activity = label

        if forceNewActivity || activities.isEmpty || (!mergeNextActivity && activities.last?.label != label) {
            activities.append(ActivityLine(label: label))
        }

        if let detail, !detail.isEmpty, !Self.isHidden(detail),
           let last = activities.indices.last,
           activities[last].subLines.last?.label != detail {
            activities[last].subLines.append(ActivitySubLine(label: detail, icon: icon))
        }
    }

    /// « Calcul terminé » ou « Calcul échoué » -> « Calcul » ; nil sinon.
    private static func finishedBase(of label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        let lower = trimmed.lowercased()
        for suffix in [" terminé", " échoué"] where lower.hasSuffix(suffix) {
            return normalized(String(trimmed.dropLast(suffix.count)))
        }
        return nil
    }

    /// « Calcul… » / « Calcul... » -> « Calcul »
    private static func normalized(_ label: String) -> String {
        var text = label.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("…") || text.hasSuffix(".") {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Masque les libellés techniques (ex : tout ce qui concerne Ollama).
    private static func isHidden(_ label: String) -> Bool {
        hiddenActivityLabels.contains(label) || label.lowercased().contains("ollama")
    }

    private func handle(_ error: SyntaxServerError) {
        if case .quotaExceeded(let q) = error { quota = q }
        let message = error.errorDescription ?? "Erreur inconnue."
        errorText = message
        Haptics.play(.error)
        ToastCenter.shared.show(.error, message)
    }

    private static func parseISO(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}
