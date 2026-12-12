import SwiftUI

struct ChatView: View {
    let conversationID: UUID
    @ObservedObject var store: ConversationStore
    @StateObject private var session: ChatSession
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var showSettings = false
    @State private var showRename = false
    @State private var showDelete = false
    @State private var newTitle = ""

    init(conversationID: UUID, store: ConversationStore) {
        self.conversationID = conversationID
        _store = ObservedObject(wrappedValue: store)
        _session = StateObject(wrappedValue: ChatSession(conversationID: conversationID, store: store))
    }

    private var messages: [DisplayMessage] {
        store.conversation(conversationID)?.messages ?? []
    }

    private var title: String {
        store.conversation(conversationID)?.title ?? "Conversation"
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespaces).isEmpty && !session.busy
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(messages) { message in
                        bubble(message)
                    }
                    if session.busy {
                        ProgressView().tint(.yellow)
                    }
                    if let error = session.errorText {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                .padding()
            }

            inputBar
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.12).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        newTitle = title
                        showRename = true
                    } label: {
                        Label("Renommer", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDelete = true
                    } label: {
                        Label("Supprimer", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        // Glisser vers la gauche : ouvre les paramètres
        .simultaneousGesture(
            DragGesture(minimumDistance: 60).onEnded { value in
                if value.translation.width < -80 && abs(value.translation.height) < 80 {
                    showSettings = true
                }
            }
        )
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView(onClose: { showSettings = false })
        }
        .alert("Renommer", isPresented: $showRename) {
            TextField("Titre", text: $newTitle)
            Button("Enregistrer") {
                store.rename(conversationID, to: newTitle)
            }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer cette conversation ?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                store.delete(conversationID)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette action est définitive.")
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Écris ton message", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))

            Button {
                let text = input
                input = ""
                Task { await session.send(text) }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.1))
                    Circle()
                        .fill(LinearGradient(colors: [.yellow, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .opacity(canSend ? 1 : 0)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSend ? Color.black : Color.secondary)
                }
                .frame(width: 42, height: 42)
                .animation(.easeInOut(duration: 0.2), value: canSend)
            }
            .disabled(!canSend)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Text(message.text)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(message.role == .user ? Color.yellow.opacity(0.25) : Color.white.opacity(0.08))
                )
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}
