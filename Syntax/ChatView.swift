import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ChatView: View {
    let conversationID: String
    let initialPrompt: String?
    @ObservedObject var store: ConversationStore
    @Binding var tabBarHidden: Bool
    @StateObject private var session: ChatSession
    @ObservedObject private var speech = SpeechService.shared
    @ObservedObject private var queue = OfflineQueue.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var inputFocused: Bool

    @State private var input = ""
    @State private var pendingImages: [Data] = []
    @State private var pendingFileName: String?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFileImporter = false
    @State private var sharePayload: SharePayload?
    @State private var showSettings = false
    @State private var showRename = false
    @State private var showDelete = false
    @State private var newTitle = ""
    @State private var isNearBottom = true
    @State private var viewportHeight: CGFloat = 600
    @State private var didAutoSend = false

    init(
        conversationID: String,
        initialPrompt: String? = nil,
        store: ConversationStore,
        tabBarHidden: Binding<Bool>
    ) {
        self.conversationID = conversationID
        self.initialPrompt = initialPrompt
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
        (!input.trimmingCharacters(in: .whitespaces).isEmpty || !pendingImages.isEmpty) && !session.busy
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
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
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { viewportHeight = geo.size.height }
                        .onChange(of: geo.size.height) { height in viewportHeight = height }
                })
                .onPreferenceChange(BottomOffsetKey.self) { minY in
                    isNearBottom = minY < viewportHeight + 80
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
                .onChange(of: session.draft) { _ in
                    if isNearBottom {
                        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                .onChange(of: session.activity) { _ in
                    if isNearBottom {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                .onAppear {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { inputFocused = false }

            quotaBar
            inputBar
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            tabBarHidden = true
            Task {
                await session.resumeIfNeeded()
                if let prompt = initialPrompt, !didAutoSend, !session.busy {
                    didAutoSend = true
                    await session.send(prompt)
                }
            }
        }
        .onDisappear {
            tabBarHidden = false
            speech.stop()
            Speaker.stop()
        }
        .onChange(of: scenePhase) { phase in
            // Au retour au premier plan, on récupère la suite ou la réponse
            // d'une génération qui a continué côté serveur.
            if phase == .active {
                Task { await session.resumeIfNeeded() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        newTitle = title
                        showRename = true
                    } label: {
                        Label(t("common.rename"), systemImage: "pencil")
                    }
                    Button {
                        sharePayload = SharePayload(items: [ConversationExporter.text(store.conversation(conversationID) ?? Conversation(title: title))])
                    } label: {
                        Label("Exporter en texte", systemImage: "doc.text")
                    }
                    Button {
                        if let conversation = store.conversation(conversationID),
                           let url = ConversationExporter.pdf(conversation) {
                            sharePayload = SharePayload(items: [url])
                        } else {
                            ToastCenter.shared.show(.error, "Export PDF impossible.")
                        }
                    } label: {
                        Label("Exporter en PDF", systemImage: "doc.richtext")
                    }
                    Button {
                        Task { await session.regenerate() }
                    } label: {
                        Label("Régénérer la réponse", systemImage: "arrow.clockwise")
                    }
                    .disabled(session.busy || messages.isEmpty)
                    Divider()
                    Button {
                        showSettings = true
                    } label: {
                        Label(t("settings.title"), systemImage: "gearshape")
                    }
                    Divider()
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
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView(onClose: { showSettings = false })
                .environmentObject(store)
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, matching: .images)
        .onChange(of: photoItems) { items in
            guard !items.isEmpty else { return }
            Task { await loadImages(items) }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, .json, .commaSeparatedText, .html],
            allowsMultipleSelection: false
        ) { result in
            handleFileResult(result)
        }
        .onChange(of: speech.transcript) { value in
            if speech.isRecording, !value.isEmpty { input = value }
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

    // MARK: - Barre de quota / file d'attente

    private var quotaBar: some View {
        HStack(spacing: 10) {
            if let quota = session.quota {
                Label("\(quota.remaining)/\(quota.limit) aujourd'hui", systemImage: "gauge")
                    .font(.caption2)
                    .foregroundStyle(quota.remaining == 0 ? Color.orange : Color.secondary)
            }
            if queue.count > 0 {
                Label("\(queue.count) en attente", systemImage: "wifi.exclamationmark")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Spacer()
            if speech.isRecording {
                Label("Dictée…", systemImage: "waveform")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            if let error = speech.errorText {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    // MARK: - Saisie

    private var inputBar: some View {
        VStack(spacing: 8) {
            if !pendingImages.isEmpty || pendingFileName != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(pendingImages.enumerated()), id: \.offset) { _, data in
                            if let image = UIImage(data: data) {
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 62, height: 62)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    Button {
                                        pendingImages.removeAll { $0 == data }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.white, .black.opacity(0.6))
                                    }
                                    .padding(2)
                                }
                            }
                        }
                        if let name = pendingFileName {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.fill")
                                Text(name).lineLimit(1)
                                Button {
                                    pendingFileName = nil
                                    input = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                            }
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                        }
                    }
                }
                .padding(.horizontal)
            }

            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button {
                        showPhotos = true
                    } label: {
                        Label("Photos", systemImage: "photo")
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Fichier texte", systemImage: "doc")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }

                TextField(t("chat.placeholder"), text: $input, axis: .vertical)
                    .focused($inputFocused)
                    .lineLimit(1...5)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))

                Button {
                    speech.toggle()
                    Haptics.play(.navigation)
                } label: {
                    Image(systemName: speech.isRecording ? "waveform.circle.fill" : "mic")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(speech.isRecording ? .red : .white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }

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
                    Button(action: sendCurrent) {
                        ZStack {
                            Circle().fill(Color.white.opacity(0.1))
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
    }

    private func sendCurrent() {
        let text = input
        let images = pendingImages
        let fileName = pendingFileName
        input = ""
        pendingImages = []
        pendingFileName = nil
        inputFocused = false
        speech.stop()
        speech.resetTranscript()
        Task { await session.send(text, images: images, fileName: fileName) }
    }

    private func loadImages(_ items: [PhotosPickerItem]) async {
        let room = max(0, 4 - pendingImages.count)
        for item in items.prefix(room) {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let jpeg = image.syntaxJPEG(maxDimension: 1400) {
                await MainActor.run { pendingImages.append(jpeg) }
            }
        }
        await MainActor.run { photoItems = [] }
    }

    private func handleFileResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8) else {
                ToastCenter.shared.show(.error, "Fichier illisible (texte UTF-8 attendu).")
                return
            }
            let clipped = String(text.prefix(20_000))
            pendingFileName = url.lastPathComponent
            input = "Contenu du fichier \(url.lastPathComponent) :\n```\n\(clipped)\n```"
            ToastCenter.shared.show(.success, "Fichier ajouté")
        case .failure:
            ToastCenter.shared.show(.error, "Impossible d'ouvrir ce fichier.")
        }
    }

    // MARK: - Bulles

    private var liveBubble: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TypingDots()
                Text(session.activity ?? "L'IA écrit…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !session.activities.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(session.activities.enumerated()), id: \.offset) { index, activity in
                        HStack(spacing: 6) {
                            Image(systemName: index == session.activities.count - 1 ? "ellipsis" : "checkmark.circle")
                                .font(.system(size: 10))
                            Text(activity)
                                .font(.caption2)
                        }
                        .foregroundStyle(index == session.activities.count - 1 ? Color.orange : Color.secondary)
                    }
                }
                .padding(.leading, 2)
            }
            if !session.draft.isEmpty {
                MarkdownView(text: session.draft)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 3) {
            HStack(alignment: .top) {
                if message.role == .user { Spacer(minLength: 40) }

                VStack(alignment: .leading, spacing: 8) {
                    if let images = message.images, !images.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(images.enumerated()), id: \.offset) { _, data in
                                if let image = UIImage(data: data) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 130, height: 130)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                    }
                    if !message.text.isEmpty {
                        if message.role == .assistant {
                            MarkdownView(text: message.text)
                                .textSelection(.enabled)
                        } else {
                            Text(message.text)
                        }
                    }
                    if let name = message.fileName {
                        Label(name, systemImage: "doc.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background {
                    if message.role == .user {
                        RoundedRectangle(cornerRadius: 16).fill(Theme.accent.opacity(0.30))
                    } else {
                        RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08))
                    }
                }

                if message.role == .assistant { Spacer(minLength: 40) }
            }

            actionBar(message)
        }
        .contextMenu {
            Button {
                copy(message.text)
            } label: {
                Label("Copier", systemImage: "doc.on.doc")
            }
            Button {
                sharePayload = SharePayload(items: [message.text])
            } label: {
                Label("Partager", systemImage: "square.and.arrow.up")
            }
            if message.role == .assistant {
                Button {
                    Haptics.play(.navigation)
                    Speaker.speak(message.text)
                } label: {
                    Label("Lire à voix haute", systemImage: "speaker.wave.2")
                }
                Button {
                    Task { await session.regenerate() }
                } label: {
                    Label("Régénérer", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    private func actionBar(_ message: DisplayMessage) -> some View {
        HStack(spacing: 14) {
            Button {
                copy(message.text)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            Button {
                sharePayload = SharePayload(items: [message.text])
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            if message.role == .assistant {
                Button {
                    Haptics.play(.navigation)
                    Speaker.speak(message.text)
                } label: {
                    Image(systemName: "speaker.wave.2")
                }
                Button {
                    Task { await session.regenerate() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(session.busy)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        ToastCenter.shared.show(.success, "Copié")
        Haptics.play(.success)
    }
}

private struct BottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Trois points animés « l'IA écrit… ».
struct TypingDots: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Color.orange)
                    .frame(width: 6, height: 6)
                    .scaleEffect(animating ? 1.0 : 0.45)
                    .opacity(animating ? 1.0 : 0.45)
                    .animation(
                        .easeInOut(duration: 0.55)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.16),
                        value: animating
                    )
            }
        }
        .onAppear { animating = true }
    }
}

extension UIImage {
    /// Redimensionne et compresse en JPEG pour rester sous la limite du
    /// serveur (25 Mo) tout en gardant une qualité lisible par le modèle.
    func syntaxJPEG(maxDimension: CGFloat) -> Data? {
        let longest = max(size.width, size.height)
        let ratio = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }
}
