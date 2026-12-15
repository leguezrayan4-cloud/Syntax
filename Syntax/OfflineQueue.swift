import Foundation

/// Un message en attente d'envoi : il contient la requête complète (avec les
/// photos déjà encodées) pour pouvoir être rejoué à l'identique. Le
/// `requestId` (= `id`) est stable : le serveur ne créera jamais deux
/// générations pour le même message, même si on réessaie plusieurs fois.
struct PendingRequest: Codable, Identifiable {
    var id: String              // = requestId
    let conversationId: String
    let messages: [APIMessage]
    let createdAt: Date
    var attempts: Int
    /// Génération déjà créée côté serveur : on la suit au lieu d'en recréer une.
    var generationId: String? = nil
}

extension SyntaxServerError {
    /// Panne passagère : le serveur est injoignable ou redémarre. Le message doit
    /// rester en file et être rejoué, jamais être jeté.
    /// (Quand le tunnel ngrok est coupé, il répond 404/502/503 : ce n'est pas une
    /// vraie erreur de l'app.)
    var isTransient: Bool {
        switch self {
        case .network: return true
        case .server(let code, _): return code == 404 || code == 408 || code >= 500
        default: return false
        }
    }

    var isNetworkFailure: Bool {
        if case .network = self { return true }
        return false
    }
}

/// File d'attente persistante. Quand l'envoi échoue faute de réseau (ou parce que
/// le serveur est coupé), la requête est conservée sur disque et rejouée
/// automatiquement : au retour du réseau, à la réouverture de l'app, et par un
/// minuteur avec délai croissant tant que le serveur ne répond pas.
///
/// Garanties :
/// - un message n'est retiré que s'il a été livré ou s'il est définitivement refusé ;
/// - une seule passe d'envoi à la fois, et chaque passe est bornée dans le temps
///   (aucun état « en cours » ne peut rester bloqué) ;
/// - un message ne devient jamais un doublon (même `requestId`).
@MainActor
final class OfflineQueue: ObservableObject {
    static let shared = OfflineQueue()

    @Published private(set) var pending: [PendingRequest] = []
    @Published private(set) var isSending = false
    /// Prochain essai automatique prévu (nil si aucun).
    @Published private(set) var retryAt: Date?

    private weak var store: ConversationStore?
    private var flushTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var failureStreak = 0

    private static let maxServerAttempts = 6
    private static let maxPassSeconds: TimeInterval = 240
    private static let backoff: [TimeInterval] = [4, 8, 15, 30, 60]

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pending-requests.json")
    }()

    private init() {
        load()
    }

    var count: Int { pending.count }

    func enqueue(conversationId: String, requestId: String, messages: [APIMessage]) {
        guard !pending.contains(where: { $0.id == requestId }) else { return }
        pending.append(PendingRequest(
            id: requestId,
            conversationId: conversationId,
            messages: messages,
            createdAt: Date(),
            attempts: 0
        ))
        save()
        // Premier essai rapide : le réseau est peut-être déjà revenu.
        scheduleRetry(after: Self.backoff[0])
    }

    /// Rejoue la file maintenant (bouton « Réessayer »).
    func retryNow() {
        guard let store else { return }
        failureStreak = 0
        Task { await flush(store: store) }
    }

    /// Abandonne tous les messages en attente (les messages restent dans les conversations).
    func discardAll() {
        retryTask?.cancel()
        retryTask = nil
        retryAt = nil
        pending.removeAll()
        save()
    }

    /// Rejoue la file. Si une passe est déjà en cours, on attend sa fin au lieu d'en
    /// lancer une seconde. `store` sert à enregistrer les réponses.
    func flush(store: ConversationStore) async {
        self.store = store
        if let running = flushTask {
            await running.value
            return
        }
        guard !pending.isEmpty else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.process()
        }
        flushTask = task
        await task.value
    }

    // MARK: - Passe d'envoi

    private enum Outcome {
        case delivered                       // réponse enregistrée, on retire le message
        case dropped(String)                 // refus définitif, on retire avec un message
        case retryLater(countsAsAttempt: Bool)
    }

    private func process() async {
        isSending = true
        defer {
            isSending = false
            flushTask = nil
        }
        retryTask?.cancel()
        retryTask = nil
        retryAt = nil

        guard let store, Connectivity.shared.isOnline else { return }

        // On parcourt chaque message au plus une fois par passe : un message qui
        // échoue ne bloque pas définitivement les suivants d'une autre conversation.
        var handled = Set<String>()
        while let item = pending.first(where: { !handled.contains($0.id) }) {
            handled.insert(item.id)
            let outcome = await send(item, store: store)

            switch outcome {
            case .delivered:
                remove(item.id)
                failureStreak = 0

            case .dropped(let reason):
                ToastCenter.shared.show(.error, reason)
                remove(item.id)

            case .retryLater(let countsAsAttempt):
                if countsAsAttempt {
                    let attempts = bumpAttempts(item.id)
                    if attempts >= Self.maxServerAttempts {
                        ToastCenter.shared.show(.error, "Le serveur ne répond pas : l'envoi en attente est abandonné. Utilise « Régénérer » plus tard.")
                        remove(item.id)
                        continue
                    }
                }
                failureStreak += 1
                let delay = Self.backoff[min(failureStreak - 1, Self.backoff.count - 1)]
                scheduleRetry(after: delay)
                return
            }
        }
    }

    private func send(_ item: PendingRequest, store: ConversationStore) async -> Outcome {
        let client = makeClient()
        do {
            // 1. Récupère la génération déjà créée, ou en crée une (idempotent grâce au requestId).
            var snapshot: GenerationSnapshot
            if let gid = item.generationId, let existing = try? await client.generation(id: gid) {
                snapshot = existing
            } else {
                snapshot = try await client.createGeneration(
                    requestId: item.id,
                    conversationId: item.conversationId,
                    messages: item.messages
                )
                setGenerationId(item.id, snapshot.id)
            }

            // 2. Attend la fin, avec une limite de temps par passe.
            let terminal = ["done", "cancelled", "failed", "interrupted"]
            let deadline = Date().addingTimeInterval(Self.maxPassSeconds)
            while !terminal.contains(snapshot.status) {
                if Date() > deadline { return .retryLater(countsAsAttempt: false) }
                try await Task.sleep(nanoseconds: 1_000_000_000)
                snapshot = try await client.generation(id: snapshot.id)
            }

            // 3. Enregistre le résultat.
            switch snapshot.status {
            case "done", "cancelled":
                if snapshot.text.isEmpty {
                    if snapshot.status == "cancelled" { return .delivered }
                    return .dropped("L'IA n'a rien répondu au message en attente. Utilise « Régénérer ».")
                }
                if !Self.alreadyInConversation(snapshot.text, conversationId: item.conversationId, store: store) {
                    store.append(
                        DisplayMessage(role: .assistant, text: snapshot.text, at: Date()),
                        to: item.conversationId
                    )
                    ToastCenter.shared.show(.success, "Réponse reçue")
                    Haptics.play(.success)
                }
                return .delivered

            case "interrupted":
                // Le serveur a redémarré en pleine génération. On garde la partie reçue,
                // sinon on relance avec un nouvel identifiant.
                if !snapshot.text.isEmpty {
                    if !Self.alreadyInConversation(snapshot.text, conversationId: item.conversationId, store: store) {
                        store.append(
                            DisplayMessage(role: .assistant, text: snapshot.text, at: Date()),
                            to: item.conversationId
                        )
                    }
                    return .delivered
                }
                restart(item.id)
                return .retryLater(countsAsAttempt: true)

            default: // failed
                return .dropped(snapshot.error ?? "L'envoi en attente a échoué.")
            }
        } catch let error as SyntaxServerError {
            switch error {
            case .quotaExceeded(let quota):
                return .dropped("Quota atteint (\(quota.used)/\(quota.limit)). Message en attente annulé.")
            case .unauthorized:
                return .dropped("Clé refusée : message en attente annulé.")
            default:
                if error.isTransient {
                    // Réseau coupé : on réessaie sans limite. Serveur en panne : nombre d'essais borné.
                    return .retryLater(countsAsAttempt: !error.isNetworkFailure)
                }
                return .dropped(error.errorDescription ?? "Envoi en attente impossible.")
            }
        } catch is CancellationError {
            return .retryLater(countsAsAttempt: false)
        } catch {
            return .retryLater(countsAsAttempt: true)
        }
    }

    // MARK: - Aides

    private func makeClient() -> SyntaxServerClient {
        SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: AIModel(rawValue: UserDefaults.standard.string(forKey: "aiModel") ?? "") ?? .free
        )
    }

    private func scheduleRetry(after seconds: TimeInterval) {
        retryTask?.cancel()
        retryAt = Date().addingTimeInterval(seconds)
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, let store = self.store else { return }
            await self.flush(store: store)
        }
    }

    /// Vrai si la réponse est déjà dans la conversation (affichée pendant le streaming
    /// ou récupérée par la reprise), ou si la conversation n'existe plus.
    private static func alreadyInConversation(_ text: String, conversationId: String, store: ConversationStore) -> Bool {
        guard let conversation = store.conversation(conversationId) else { return true }
        return conversation.messages.suffix(4).contains { $0.role == .assistant && $0.text == text }
    }

    private func setGenerationId(_ id: String, _ generationId: String) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending[index].generationId = generationId
        save()
    }

    @discardableResult
    private func bumpAttempts(_ id: String) -> Int {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return 0 }
        pending[index].attempts += 1
        save()
        return pending[index].attempts
    }

    /// Repart de zéro côté serveur (nouvel identifiant), en gardant la place dans la file.
    private func restart(_ id: String) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let old = pending[index]
        pending[index] = PendingRequest(
            id: UUID().uuidString,
            conversationId: old.conversationId,
            messages: old.messages,
            createdAt: old.createdAt,
            attempts: old.attempts
        )
        save()
    }

    private func remove(_ id: String) {
        pending.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? SyntaxJSON.decoder.decode([PendingRequest].self, from: data) else { return }
        pending = decoded
    }

    private func save() {
        if let data = try? SyntaxJSON.encoder.encode(pending) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
