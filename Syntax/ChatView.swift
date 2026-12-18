import SwiftUI

struct Message: Identifiable {
    let id = UUID()
    let role: String   // "user" ou "assistant"
    var text: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var input = ""
    @Published var isWriting = false
    @Published var errorText: String?

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWriting else { return }
        input = ""
        errorText = nil
        messages.append(Message(role: "user", text: text))
        messages.append(Message(role: "assistant", text: ""))
        isWriting = true

        // Historique envoyé au serveur (sans la bulle vide de l'IA)
        let history: [[String: String]] = messages.dropLast().map {
            ["role": $0.role, "content": $0.text]
        }
        Task { await stream(history: history) }
    }

    private func stream(history: [[String: String]]) async {
        defer { isWriting = false }
        do {
            var request = URLRequest(url: Config.serverURL.appendingPathComponent("api/chat"))
            request.httpMethod = "POST"
            request.timeoutInterval = 300
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(Config.apiKey, forHTTPHeaderField: "X-Syntax-Key")
            request.setValue("true", forHTTPHeaderField: "ngrok-skip-browser-warning")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["messages": history])

            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw NSError(domain: "Syntax", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Le serveur a refusé la requête."])
            }

            for try await line in bytes.lines {
                guard let data = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let token = obj["t"] as? String, !messages.isEmpty {
                    messages[messages.count - 1].text += token
                }
                if let err = obj["error"] as? String {
                    throw NSError(domain: "Syntax", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: err])
                }
            }
        } catch {
            errorText = error.localizedDescription
            if messages.last?.role == "assistant", messages.last?.text.isEmpty == true {
                messages.removeLast()
            }
        }
    }
}

struct ChatView: View {
    @StateObject private var vm = ChatViewModel()
    @State private var showSettings = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(vm.messages) { msg in
                                MessageBubble(message: msg)
                                    .id(msg.id)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: vm.messages.last?.text) { _ in
                        if let id = vm.messages.last?.id {
                            proxy.scrollTo(id, anchor: .bottom)
                        }
                    }
                }

                if let err = vm.errorText {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Écris à Syntax…", text: $vm.input, axis: .vertical)
                        .lineLimit(1...5)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        vm.send()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                    }
                    .disabled(vm.isWriting || vm.input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding()
            }
            .navigationTitle("Syntax")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct MessageBubble: View {
    let message: Message
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue

    private var aiFont: AIFont {
        AIFont(rawValue: aiFontRaw) ?? .nunito
    }

    var body: some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 40) }
            Text(message.text.isEmpty ? "…" : message.text)
                .font(message.role == "assistant" ? aiFont.font(size: 17) : .body)
                .textSelection(.enabled)
                .padding(12)
                .background(message.role == "user" ? Color.blue : Color(.secondarySystemBackground))
                .foregroundColor(message.role == "user" ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            if message.role == "assistant" { Spacer(minLength: 40) }
        }
    }
}
