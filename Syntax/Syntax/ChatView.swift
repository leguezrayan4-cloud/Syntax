import SwiftUI
import UIKit

private struct BottomMarker: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ChatView: View {
    let conversationID: UUID
    @ObservedObject var store: ConversationStore
    @StateObject private var session: ChatSession
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var showSettings = false
    @State private var showQuota = false
    @State private var showRename = false
    @State private var showDelete = false
    @State private var newTitle = ""
    @State private var isAtBottom = true
    @State private var keyboardVisible = false
    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue

    init(conversationID: UUID, store: ConversationStore) {
        self.conversationID = conversationID
        _store = ObservedObject(wrappedValue: store)
        _session = StateObject(wrappedValue: ChatSession(conversationID: conversationID, store: store))
    }

    private var messages: [DisplayMessage] { store.conversation(conversationID)?.messages ?? [] }
    private var title: String { store.conversation(conversationID)?.title ?? "Conversation" }
    private var canSend: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !session.busy }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollViewReader { reader in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 13) {
                                ForEach(messages) { message in bubble(message).id(message.id) }
                                if session.busy { HStack { ProgressView().tint(.orange); Text("Syntax réfléchit…").font(.caption).foregroundStyle(.secondary) }.padding(.horizontal) }
                                if let error = session.errorText { Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal) }
                                Color.clear.frame(height: 1).id("BOTTOM").background(GeometryReader { geo in Color.clear.preference(key: BottomMarker.self, value: geo.frame(in: .global).maxY) })
                            }.padding(.horizontal).padding(.top, 14).padding(.bottom, 12)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .simultaneousGesture(TapGesture().onEnded { _ in
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        })
                        .onPreferenceChange(BottomMarker.self) { bottomY in
                            isAtBottom = bottomY <= proxy.frame(in: .global).maxY + 28
                        }
                        .onChange(of: messages.count) { _ in
                            withAnimation(.easeOut(duration: 0.22)) { reader.scrollTo("BOTTOM", anchor: .bottom) }
                        }
                        .onChange(of: keyboardVisible) { visible in
                            if visible { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { withAnimation { reader.scrollTo("BOTTOM", anchor: .bottom) } } }
                        }
                        if !isAtBottom && messages.count > 1 {
                            Button { withAnimation(.spring(response: 0.35)) { reader.scrollTo("BOTTOM", anchor: .bottom) }; Haptics.play() } label: { CircleIconLabel(systemName: "arrow.down", size: 42) }
                                .padding(.trailing, 16).padding(.bottom, 14).transition(.scale.combined(with: .opacity))
                        }
                    }
                }
            }
            inputBar
        }
        .background(AppBackground())
        .toolbar(Prefs.hideTabBarInChat ? .hidden : .visible, for: .tabBar)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { newTitle = title; showRename = true } label: { Label("Renommer", systemImage: "pencil") }
                    Button { showQuota = true } label: { Label("Voir le quota", systemImage: "gauge.with.dots.needle.67") }
                    Button { showSettings = true } label: { Label("Paramètres", systemImage: "gearshape") }
                    Button(role: .destructive) { showDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.orange) }
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 60).onEnded { value in
            if value.translation.width < -90 && abs(value.translation.height) < 70 { showSettings = true }
        })
        .fullScreenCover(isPresented: $showSettings) { SettingsView(onClose: { showSettings = false }) }
        .sheet(isPresented: $showQuota) { quotaSheet.presentationDetents([.medium]).presentationDragIndicator(.visible) }
        .alert("Renommer", isPresented: $showRename) {
            TextField("Titre", text: $newTitle)
            Button("Enregistrer") { store.rename(conversationID, to: newTitle); Toaster.shared.show("Conversation renommée") }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer cette conversation ?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { store.delete(conversationID); Toaster.shared.show("Conversation supprimée"); dismiss() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Cette action est définitive.") }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                Button { showQuota = true; Haptics.play() } label: { CircleIconLabel(systemName: "gauge.with.dots.needle.67", size: 39) }
                    .accessibilityLabel("Voir le quota")
                Menu {
                    ForEach(AIModel.allCases) { model in
                        Button {
                            aiModel = model.rawValue
                            Haptics.play()
                            Toaster.shared.show("Modèle : \(model.title)", kind: .info)
                        } label: {
                            if aiModel == model.rawValue { Label(model.title, systemImage: "checkmark") }
                            else { Text(model.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) { Image(systemName: "sparkles"); Text(AIModel(rawValue: aiModel)?.shortTitle ?? "Free"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 11).frame(height: 39).background(Theme.card, in: Capsule()).overlay(Capsule().stroke(Theme.stroke))
                }.accessibilityLabel("Sélectionner le modèle")
                TextField("Écris ton message…", text: $input, axis: .vertical)
                    .lineLimit(1...5).padding(.horizontal, 15).padding(.vertical, 11)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.stroke))
                Button {
                    let text = input; input = ""; Haptics.play(); Task { await session.send(text) }
                } label: { CircleIconLabel(systemName: "arrow.up", size: 43, enabled: canSend) }
                    .disabled(!canSend).accessibilityLabel("Envoyer le message")
            }
        }.padding(.horizontal, 12).padding(.vertical, 9).background(Theme.background.opacity(0.96))
    }

    private var quotaSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                CircleIconLabel(systemName: "gauge.with.dots.needle.67", size: 58)
                Text("Quota Syntax").font(.title2.bold())
                Text("Le suivi du quota et de sa réinitialisation sera disponible lorsque le serveur Syntax exposera son service de quota.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)
                Label("Serveur de quota non connecté", systemImage: "externaldrive.badge.questionmark").font(.footnote).foregroundStyle(.orange)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(AppBackground())
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { showQuota = false }.tint(.orange) } }
        }
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 42) }
            Text(message.text).textSelection(.enabled).padding(13)
                .background(message.role == .user ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.card), in: RoundedRectangle(cornerRadius: 17))
                .foregroundStyle(message.role == .user ? Color.black : Color.white)
            if message.role == .assistant { Spacer(minLength: 42) }
        }
    }
}

private extension AIModel {
    var shortTitle: String { switch self { case .free: return "Free"; case .trust: return "Trust"; case .pro: return "Pro" } }
}
