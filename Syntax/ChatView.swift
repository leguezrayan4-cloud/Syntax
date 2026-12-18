import SwiftUI
import UIKit

struct Message: Identifiable {
    let id = UUID()
    let role: String   // "user" ou "assistant"
    var text: String
    var reasoning: String = ""       // texte de réflexion de l'IA
    var reasoningDone = false        // true dès que la réponse commence
    var reasoningExpanded = false    // ligne « Réflexion » dépliée ?
    var activities: [String] = []    // lignes d'activité (Calcul, Météo…)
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

    func toggleReasoning(_ id: UUID) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[i].reasoningExpanded.toggle()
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
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      !messages.isEmpty else { continue }
                let last = messages.count - 1

                if let r = obj["r"] as? String {
                    messages[last].reasoning += r
                }
                if let t = obj["t"] as? String {
                    messages[last].reasoningDone = true
                    messages[last].text += t
                }
                if let a = obj["a"] as? String {
                    messages[last].activities.append(a)
                }
                if let err = obj["error"] as? String {
                    throw NSError(domain: "Syntax", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: err])
                }
            }
            if !messages.isEmpty { messages[messages.count - 1].reasoningDone = true }
        } catch {
            errorText = error.localizedDescription
            if messages.last?.role == "assistant", messages.last?.text.isEmpty == true,
               messages.last?.reasoning.isEmpty == true {
                messages.removeLast()
            }
        }
    }
}

/// Ferme le clavier, où que l'on tape hors de la zone de saisie.
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct ChatView: View {
    @StateObject private var vm = ChatViewModel()
    @State private var showSettings = false
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue

    private var aiFont: AIFont {
        AIFont(rawValue: aiFontRaw) ?? .nunito
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 0) {
                header

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(vm.messages) { msg in
                                MessageView(
                                    message: msg,
                                    aiFont: aiFont,
                                    showCursor: vm.isWriting && msg.id == vm.messages.last?.id,
                                    onToggleReasoning: { vm.toggleReasoning(msg.id) }
                                )
                                .id(msg.id)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onTapGesture { hideKeyboard() }
                    .onChange(of: vm.messages.last?.text) { _ in
                        if let id = vm.messages.last?.id {
                            proxy.scrollTo(id, anchor: .bottom)
                        }
                    }
                }

                if let err = vm.errorText {
                    Text("! \(err)")
                        .font(Term.mono(13))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                }

                inputBar
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private var header: some View {
        HStack {
            Circle()
                .fill(Term.ok)
                .frame(width: 8, height: 8)
            Text("syntax ~ ia")
                .font(Term.mono(15))
                .foregroundColor(Term.text)
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .foregroundColor(Term.muted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Term.panel.ignoresSafeArea(.container, edges: .top))
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .bottom)
    }

    private var inputBar: some View {
        let empty = vm.input.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(alignment: .center, spacing: 10) {
            Text("$")
                .font(Term.mono(16))
                .foregroundColor(Term.accent)
            TextField("écris un message…", text: $vm.input, axis: .vertical)
                .font(Term.mono(15))
                .foregroundColor(Term.text)
                .lineLimit(1...5)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                vm.send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Term.background)
                    .frame(width: 30, height: 30)
                    .background(Term.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(vm.isWriting || empty)
            .opacity(vm.isWriting || empty ? 0.4 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Term.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Term.border, lineWidth: 1))
        .padding(12)
    }
}

/// Un message façon terminal : l'utilisateur à droite dans une bulle, Syntax en « syntax › ».
struct MessageView: View {
    let message: Message
    let aiFont: AIFont
    let showCursor: Bool
    let onToggleReasoning: () -> Void

    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(Term.mono(15))
                    .foregroundColor(Term.text)
                    .textSelection(.enabled)
                    .padding(12)
                    .background(Term.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Term.accent.opacity(0.5), lineWidth: 1))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("syntax ›")
                    .font(Term.mono(12))
                    .foregroundColor(Term.ok)

                ForEach(Array(message.activities.enumerated()), id: \.offset) { _, act in
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Term.ok)
                        Text(act)
                            .font(Term.mono(12))
                            .foregroundColor(Term.muted)
                    }
                }

                if !message.reasoning.isEmpty {
                    ReasoningLine(
                        done: message.reasoningDone,
                        expanded: message.reasoningExpanded,
                        text: message.reasoning,
                        onTap: onToggleReasoning
                    )
                }

                if !message.text.isEmpty || message.reasoning.isEmpty {
                    Text((message.text.isEmpty ? "…" : message.text) + (showCursor ? " ▌" : ""))
                        .font(aiFont.font(size: 17))
                        .foregroundColor(Term.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Ligne « Réflexion » : en cours, puis terminée. Un tap la déroule pour lire le texte.
struct ReasoningLine: View {
    let done: Bool
    let expanded: Bool
    let text: String
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(Term.ok)
                } else {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(Term.accent)
                }
                Text(done ? "Réflexion" : "Réflexion…")
                    .font(Term.mono(13))
                    .foregroundColor(Term.text)
                Spacer()
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Term.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Term.panel)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Term.border, lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { onTap() }

            if expanded {
                Text(text)
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Term.panel.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        Rectangle().fill(Term.accent.opacity(0.6)).frame(width: 2),
                        alignment: .leading
                    )
            }
        }
    }
}
