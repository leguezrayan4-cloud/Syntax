import Foundation

/// Écoute `/api/events` (Server-Sent Events) pour savoir quand un AUTRE
/// appareil a modifié les conversations, et déclenche alors un `pull()`.
/// Se reconnecte automatiquement en cas de coupure réseau, avec un délai
/// croissant pour ne pas marteler le serveur.
@MainActor
final class SyncService {
    private let store: ConversationStore
    private var task: Task<Void, Never>?
    private var reconnectDelay: UInt64 = 1

    init(store: ConversationStore) {
        self.store = store
    }

    func start() {
        stop()
        task = Task { [weak self] in
            await self?.loop()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func loop() async {
        while !Task.isCancelled {
            guard ServerCredentials.isConfigured else {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                continue
            }
            do {
                try await listenOnce()
                reconnectDelay = 1 // connexion propre : on repart de zéro
            } catch {
                // Coupure réseau ou serveur éteint : on réessaiera après un
                // délai croissant (1s, 2s, 4s… jusqu'à 30s maximum).
            }
            guard !Task.isCancelled else { break }
            try? await Task.sleep(nanoseconds: reconnectDelay * 1_000_000_000)
            reconnectDelay = min(reconnectDelay * 2, 30)
        }
    }

    private func listenOnce() async throws {
        let client = SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: .free
        )
        let req = try client.eventsRequest()
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw SyntaxServerError.server((response as? HTTPURLResponse)?.statusCode ?? 0, "Flux d'événements refusé.")
        }
        for try await line in bytes.lines {
            if Task.isCancelled { return }
            guard line.hasPrefix("event:") else { continue }
            let event = line.dropFirst("event:".count).trimmingCharacters(in: .whitespaces)
            if event == "conversations_updated" {
                await store.pull()
            }
        }
    }
}
