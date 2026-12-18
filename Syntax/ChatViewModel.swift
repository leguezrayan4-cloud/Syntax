import SwiftUI

struct Message: Identifiable {
    let id = UUID()
    let role: String            // "user" ou "assistant"
    var text: String
    var reasoning: String = ""
    var reasoningDone = true
    var reasoningExpanded = false
    var activities: [String] = []
    var queued = false          // message en attente (pas de réseau)
}

struct Outgoing {
    let bubbleID: UUID
    let text: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var input = ""
    @Published var isWriting = false
    @Published var errorText: String?
    @Published var conversations: [ServerConversation] = []
    @Published var currentID: String?
    @Published var queue: [Outgoing] = []

    private var draining = false
    private let networkCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .timedOut,
        .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
    ]

    // MARK: Conversations

    func newChat() {
        guard !isWriting else { return }
        currentID = nil
        messages = []
        queue = []
        errorText = nil
    }

    func loadList() async {
        if let r = try? await API.send(ConversationList.self, "GET", "api/conversations") {
            conversations = r.conversations
        }
    }

    func open(_ c: ServerConversation) async {
        guard !isWriting else { return }
        do {
            let d = try await API.send(ServerConversationDetail.self, "GET", "api/conversations/\(c.id)")
            currentID = d.id
            messages = d.messages.map { Message(role: $0.role, text: $0.content, reasoning: $0.reasoning ?? "") }
            queue = []
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    func rename(_ c: ServerConversation, to title: String) async {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        _ = try? await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["title": t])
        await loadList()
    }

    func togglePin(_ c: ServerConversation) async {
        _ = try? await API.send(PatchReply.self, "PATCH", "api/conversations/\(c.id)", body: ["pinned": !c.pinned])
        await loadList()
    }

    func delete(_ c: ServerConversation) async {
        _ = try? await API.send(OKReply.self, "DELETE", "api/conversations/\(c.id)")
        if currentID == c.id { newChat() }
        await loadList()
    }

    func exportText() -> String {
        messages.map { ($0.role == "user" ? "Toi : " : "Syntax : ") + $0.text }
            .joined(separator: "\n\n")
    }

    // MARK: Envoi avec file d'attente hors-ligne

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        errorText = nil
        if currentID == nil { currentID = UUID().uuidString.lowercased() }
        let bubble = Message(role: "user", text: text)
        messages.append(bubble)
        queue.append(Outgoing(bubbleID: bubble.id, text: text))
        Task { await drain() }
    }

    /// Envoie les messages en attente, dans l'ordre. S'arrête si le réseau manque.
    func drain() async {
        guard !draining else { return }
        draining = true
        defer { draining = false; isWriting = false }
        while let next = queue.first {
            isWriting = true
            let ok = await stream(next)
            if !ok { break }
            queue.removeFirst()
        }
        await loadList()
    }

    /// Supprime les messages en attente (et leurs bulles).
    func clearQueue() {
        let ids = Set(queue.map { $0.bubbleID })
        messages.removeAll { ids.contains($0.id) }
        queue = []
        errorText = nil
    }

    private func stream(_ item: Outgoing) async -> Bool {
        guard let uIndex = messages.firstIndex(where: { $0.id == item.bubbleID }) else { return true }
        messages[uIndex].queued = false

        let history: [[String: String]] = messages[0...uIndex]
            .filter { !$0.text.isEmpty }
            .map { ["role": $0.role, "content": $0.text] }

        let placeholder = Message(role: "assistant", text: "")
        let aID = placeholder.id
        messages.append(placeholder)
        func index() -> Int? { messages.firstIndex { $0.id == aID } }

        do {
            var body: [String: Any] = ["messages": history]
            if let c = currentID { body["conversationId"] = c }
            let req = try API.request("POST", "api/chat", body: body, timeout: 300)
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                throw APIError(message: "Le serveur a refusé la requête.")
            }
            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                guard let i = index() else { break }
                if let r = obj["r"] as? String { messages[i].reasoning += r }
                if let t = obj["t"] as? String {
                    messages[i].reasoningDone = true
                    messages[i].text += t
                }
                if let a = obj["a"] as? String { messages[i].activities.append(a) }
                if let cid = obj["conversationId"] as? String { currentID = cid }
                if obj["title"] != nil { await loadList() }
                if let err = obj["error"] as? String { throw APIError(message: err) }
            }
            if let i = index() {
                messages[i].reasoningDone = true
                if messages[i].text.isEmpty && messages[i].reasoning.isEmpty { messages.remove(at: i) }
            }
            return true
        } catch let e as URLError where networkCodes.contains(e.code) {
            if let i = index(), messages[i].text.isEmpty { messages.remove(at: i) }
            messages[uIndex].queued = true
            errorText = "Pas de connexion : ton message attend le retour du réseau."
            return false
        } catch {
            if let i = index(), messages[i].text.isEmpty { messages.remove(at: i) }
            errorText = error.localizedDescription
            return true
        }
    }
}
