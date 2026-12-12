import SwiftUI

struct ChatView: View {
    let conversationID: String
    @ObservedObject var store: ConversationStore
    @Binding var tabBarHidden: Bool
    @StateObject private var session: ChatSession
    @Environment(\.dismiss) private var dismiss
    @FocusState private var inputFocused: Bool

    @State private var input = ""
    @State private var showSettings = false
    @State private var showRename = false
    @State private var showDelete = false
    @State private var newTitle = ""
    @State private var isNearBottom = true

    init(conversationID: String, store: ConversationStore, tabBarHidden: Binding<Bool>) {
        self.conversationID = conversationID
        _store = ObservedObject(wrappedValue: store)
        _tabBarHidden = tabBarHidden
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
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(messages) { message in
                            bubble(message)
                                .id(message.id)
                        }
                        if session.busy {
                            liveBubble
                        }
                        if let error = session.errorText {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                        // Ancre invisible utilisée pour savoir si on est "en bas"
                        Color.clear.frame(height: 1)
                            .id("bottom")
                            .background(GeometryReader { proxy in
                                Color.clear.preference(key: BottomOffsetKey.self, value: proxy.frame(in: .named("scroll")).minY)
                            })
                    }
                    .padding()
                    .animation(.easeOut(duration: 0.2), value: messages.count)
                }
                .coordinateSpace(name: "scroll")
                .onPreferenceChange(BottomOffsetKey.self) { minY in
                    // La flèche apparaît dès qu'on n'est plus tout en bas,
                    // même avec un petit décalage (seuil volontairement bas).
                    isNearBottom = minY < 700
                }
                .overlay(alignment: .bottomTrailing) {
                    if !isNearBottom {
                        Button {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                proxy.scrollTo("bottom", anchor: .bottom)
                            }
                            Haptics.play(.navigation)
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Theme.gradient))
                                .shadow(radius: 4)
                        }
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .onChange(of: messages.count) { _ in
                    if isNearBottom {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                .onAppear {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            // Toucher une zone vide ferme le clavier (section F).
            .contentShape(Rectangle())
            .onTapGesture { inputFocused = false }

            inputBar
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            tabBarHidden = true
            Task { await session.resumeIfNeeded() }
        }
        .onDisappear { tabBarHidden = false }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        newTitle = title
                        showRename = true
                    } label: {
                        Label(t("common.rename"), systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDelete = true
                    } label: {
                        Label(t("common.delete"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 60).onEnded { value in
                if value.translation.width < -80 && abs(value.translation.height) < 80 {
                    showSettings = true
                }
            }
        )
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView(onClose: { showSettings = false })
                .environmentObject(store)
        }
        .alert(t("common.rename"), isPresented: $showRename) {
            TextField(t("common.rename"), text: $newTitle)
            Button(t("common.save")) {
                store.rename(conversationID, to: newTitle)
                ToastCenter.shared.show(.success, t("toast.renamed"))
                Haptics.play(.success)
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(t("common.delete"), isPresented: $showDelete, titleVisibility: .visible) {
            Button(t("common.delete"), role: .destructive) {
                store.delete(conversationID)
                ToastCenter.shared.show(.info, t("toast.deleted"))
                Haptics.play(.warning)
                dismiss()
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(t("chat.placeholder"), text: $input, axis: .vertical)
                .focused($inputFocused)
                .lineLimit(1...5)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))

            if session.busy {
                Button {
                    Haptics.play(.warning)
                    session.stop()
                } label: {
                    ZStack {
                        Circle().fill(Color.white.opacity(0.14))
                        Image(systemName: "stop.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 42, height: 42)
                }
            } else {
            Button {
                let text = input
                input = ""
                inputFocused = false
                Task { await session.send(text) }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.1))
                    Circle()
                        .fill(Theme.gradient)
                        .opacity(canSend ? 1 : 0)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSend ? Color.white : Color.secondary)
                }
                .frame(width: 42, height: 42)
                .animation(.easeInOut(duration: 0.2), value: canSend)
            }
            .disabled(!canSend)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    // Réponse en cours : activité réelle du serveur + texte reçu au fil de l'eau
    private var liveBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.activity ?? "L'IA écrit…")
                .font(.caption)
                .foregroundStyle(.secondary)
            if session.draft.isEmpty {
                ProgressView().tint(.orange)
            } else {
                Text(session.draft)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Text(message.text)
                .padding(12)
                .background {
                    if message.role == .user {
                        RoundedRectangle(cornerRadius: 16).fill(Theme.gradient.opacity(0.35))
                    } else {
                        RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08))
                    }
                }
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}

private struct BottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
