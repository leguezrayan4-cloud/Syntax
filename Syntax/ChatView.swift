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
    @State private var pendingFiles: [AttachedFile] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFileImporter = false
    @State private var showAttachChoice = false
    @State private var showModelPicker = false
    @State private var showDrawer = false
    @State private var showScheduleSheet = false
    @State private var scheduleText = ""
    @State private var showScheduled = false
    /// Le clavier était ouvert avant le panneau : on le rouvre à la fermeture.
    @State private var keyboardWasOpen = false
    @ObservedObject private var catalog = ModelCatalog.shared
    @AppStorage(ChosenModel.key) private var chosenModel = ""
    @AppStorage("aiModel") private var tierRaw = AIModel.free.rawValue
    @State private var showAttachments = false
    @State private var viewing: AttachmentEntry?
    @State private var sharePayload: SharePayload?
    @State private var showRename = false
    @State private var showDelete = false
    @State private var showExportFormat = false
    @State private var newTitle = ""
    @State private var didAutoSend = false
    @State private var editingMessageId: UUID?
    @State private var editText = ""
    @State private var chatLocked = false
    @State private var showPrompts = false
    @State private var shareLink: SharePayload?
    @State private var dictationBase = ""
    @ObservedObject private var connectivity = Connectivity.shared

    // Défilement : le bouton « retour en bas » et le suivi automatique.
    @State private var viewportHeight: CGFloat = 0
    @State private var showScrollDown = false
    @State private var autoFollow = true
    @State private var isDragging = false

    init(
        conversationID: String,
        initialPrompt: String? = nil,
        store: ConversationStore,
        tabBarHidden: Binding<Bool>
    ) {
        self.conversationID = conversationID
        self.initialPrompt = initialPrompt
        self.store = store
        _tabBarHidden = tabBarHidden
        _session = StateObject(wrappedValue: ChatSession(conversationID: conversationID, store: store))
    }

    private var conversation: Conversation? {
        store.conversation(conversationID)
    }

    private var messages: [DisplayMessage] {
        conversation?.messages ?? []
    }

    /// Messages affichés : la réponse en cours de régénération reste cachée jusqu'à la nouvelle.
    private var visibleMessages: [DisplayMessage] {
        messages.filter { $0.id != session.replacingMessageId }
    }

    /// Messages de l'utilisateur pas encore partis (file d'attente hors ligne) :
    /// ce sont les derniers messages « user » de la conversation, sans réponse après eux.
    private var pendingMessageIDs: Set<UUID> {
        let count = queue.pending.filter { $0.conversationId == conversationID }.count
        guard count > 0 else { return [] }
        var ids = Set<UUID>()
        for message in messages.reversed() {
            guard message.role == .user, ids.count < count else { break }
            ids.insert(message.id)
        }
        return ids
    }

    private var title: String {
        conversation?.title ?? "Conversation"
    }

    private var canSend: Bool {
        let hasText = !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || !pendingImages.isEmpty || !pendingFiles.isEmpty || speech.isRecording) && !session.busy
    }

    private var isEditingMessage: Bool {
        editingMessageId != nil
    }

    /// Le message saisi peut être programmé (texte seul, sans pièce jointe).
    private var canScheduleInput: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pendingImages.isEmpty
            && pendingFiles.isEmpty
            && !speech.isRecording
    }

    private var activeScheduledCount: Int {
        session.scheduled.filter { $0.isActive }.count
    }

    /// Tous les fichiers joints de la conversation, pour la liste et la visionneuse.
    private var attachmentEntries: [AttachmentEntry] {
        var result: [AttachmentEntry] = []
        for message in messages {
            for (index, data) in (message.images ?? []).enumerated() {
                if let image = UIImage(data: data) {
                    result.append(AttachmentEntry(id: "\(message.id)-\(index)", name: "Photo", kind: .image(image)))
                }
            }
            for file in message.files ?? [] {
                result.append(entry(for: file))
            }
        }
        return result
    }

    private func entry(for file: AttachedFile) -> AttachmentEntry {
        let url = AttachmentStore.url(for: file)
        let kind: AttachmentEntry.Kind = file.kind == .video ? .video(url) : .document(url)
        return AttachmentEntry(id: file.id, name: file.name, kind: kind)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            chatBody
                .offset(x: showDrawer ? 300 : 0)
                .overlay {
                    // Toucher la conversation décalée referme le panneau.
                    if showDrawer {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.25)) { showDrawer = false }
                                if keyboardWasOpen { inputFocused = true }
                            }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .syntaxConversationAction)) { note in
                    guard let info = note.userInfo,
                          info["id"] as? String == conversationID,
                          let action = info["action"] as? String else { return }
                    switch action {
                    case "rename":
                        newTitle = title
                        showRename = true
                    case "export":
                        showExportFormat = true
                    case "share":
                        shareReadOnly()
                    case "delete":
                        showDelete = true
                    default:
                        break
                    }
                }
            ConversationDrawer(store: store, currentID: conversationID)
                .zIndex(1)
                .opacity(showDrawer ? 1 : 0)
                .allowsHitTesting(showDrawer)
        }
        .animation(.easeOut(duration: 0.25), value: showDrawer)
    }

    private var chatBody: some View {
        VStack(spacing: 0) {
            Group {
                if messages.isEmpty && !session.busy {
                    emptyChatState
                } else {
                    conversationScroll
                }
            }
            quotaBar
            inputBar
        }
        .background(Rectangle().fill(Theme.backgroundGradient).ignoresSafeArea())
        .overlay {
            if chatLocked {
                chatLockOverlay
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if !chatLocked {
            ToolbarItem(placement: .principal) {
                Text(chatLocked ? "" : title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 220)
            }

            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if showDrawer {
                        withAnimation(.easeOut(duration: 0.25)) { showDrawer = false }
                        if keyboardWasOpen { inputFocused = true }
                    } else {
                        keyboardWasOpen = inputFocused
                        inputFocused = false
                        withAnimation(.easeOut(duration: 0.25)) { showDrawer = true }
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showPrompts = true
                } label: {
                    Image(systemName: "text.quote")
                }
                if !attachmentEntries.isEmpty {
                    Button {
                        showAttachments = true
                    } label: {
                        Image(systemName: "paperclip")
                    }
                }
                Button {
                    inputFocused = false
                    showScheduled = true
                    Task { await session.loadScheduled() }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "calendar.badge.clock")
                        if activeScheduledCount > 0 {
                            Circle()
                                .fill(Theme.accent)
                                .frame(width: 7, height: 7)
                                .offset(x: 3, y: -3)
                        }
                    }
                }
                .accessibilityLabel("Messages programmés")
                Menu {
                    Button {
                        store.togglePin(conversationID)
                    } label: {
                        Label(conversation?.pinned == true ? "Désépingler" : "Épingler",
                              systemImage: conversation?.pinned == true ? "pin.slash" : "pin")
                    }
                    Button {
                        store.toggleLock(conversationID)
                    } label: {
                        Label(conversation?.locked == true ? "Déverrouiller la conversation" : "Verrouiller la conversation",
                              systemImage: conversation?.locked == true ? "lock.open" : "lock")
                    }
                    Button {
                        newTitle = title
                        showRename = true
                    } label: {
                        Label(t("common.rename"), systemImage: "pencil")
                    }
                    Menu {
                        if addableProjects.isEmpty {
                            Text("Aucun projet disponible")
                        }
                        ForEach(addableProjects) { project in
                            Button(project.name) {
                                store.addConversations([conversationID], to: project.id)
                                ToastCenter.shared.show(.success, "Ajoutée au projet « \(project.name) »")
                                Haptics.play(.success)
                            }
                        }
                        if conversation?.projectId != nil {
                            Divider()
                            Button {
                                store.removeConversationFromProject(conversationID)
                                ToastCenter.shared.show(.info, "Retirée du projet")
                            } label: {
                                Label("Retirer du projet", systemImage: "folder.badge.minus")
                            }
                        }
                    } label: {
                        Label("Ajouter à un projet", systemImage: "folder.badge.plus")
                    }
                    Button {
                        shareReadOnly()
                    } label: {
                        Label("Partager en lecture seule", systemImage: "link")
                    }
                    Button {
                        showExportFormat = true
                    } label: {
                        Label(t("chat.export"), systemImage: "square.and.arrow.down")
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
        }
        .onAppear {
            tabBarHidden = true
            if conversation?.locked == true {
                chatLocked = true
                Task { await unlockChat() }
            }
            Task {
                await session.resumeIfNeeded()
                await session.loadScheduled()
                if let prompt = initialPrompt, !didAutoSend, !session.busy {
                    didAutoSend = true
                    await session.send(prompt)
                }
            }
        }
        .onDisappear {
            speech.stop()
            Speaker.stop()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task {
                    await session.resumeIfNeeded()
                    await session.loadScheduled()
                }
            }
        }
        .sheet(item: $shareLink) { payload in
            ShareSheet(items: payload.items)
        }
        .sheet(item: $sharePayload) { payload in
            ShareSheet(items: payload.items)
        }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(needsVision: needsVision, chosen: $chosenModel, tierRaw: $tierRaw)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showPrompts) {
            NavigationStack {
                PromptsView(onPick: { prompt in
                    insertPrompt(prompt)
                    showPrompts = false
                })
            }
        }
        .sheet(isPresented: $showScheduleSheet) {
            ScheduleMessageSheet(session: session, text: scheduleText) {
                input = ""
                ToastCenter.shared.show(.success, "Message programmé")
                Haptics.play(.success)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showScheduled) {
            ScheduledMessagesSheet(session: session)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showAttachments) {
            AttachmentsSheet(entries: attachmentEntries)
        }
        .fullScreenCover(item: $viewing) { entry in
            AttachmentViewer(entry: entry)
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItems, matching: .any(of: [.images, .videos]))
        .onChange(of: photoItems) { items in
            guard !items.isEmpty else { return }
            Task { await loadItems(items) }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            handleFileResult(result)
        }
        .onChange(of: speech.transcript) { value in
            // Le texte dicté remplace la partie en cours, sans jamais dupliquer ce qui était déjà écrit.
            guard speech.isRecording else { return }
            input = composedDictation(value)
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
                if session.busy {
                    session.stop()
                }
                store.delete(conversationID)
                ToastCenter.shared.show(.info, t("toast.deleted"))
                Haptics.play(.warning)
                dismiss()
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(t("chat.export.format"), isPresented: $showExportFormat, titleVisibility: .visible) {
            Button(t("chat.export.text")) {
                exportAsText()
            }
            Button(t("chat.export.pdf")) {
                exportAsPDF()
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog("Fichier ou photo", isPresented: $showAttachChoice, titleVisibility: .visible) {
            Button("Photos et vidéos") {
                showPhotos = true
            }
            Button("Fichier") {
                showFileImporter = true
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
    }

    // MARK: - Défilement

    private var conversationScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(visibleMessages) { message in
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
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                        .background(GeometryReader { geo in
                            Color.clear.preference(
                                key: BottomOffsetKey.self,
                                value: geo.frame(in: .named("scroll")).minY
                            )
                        })
                }
                .padding()
            }
            .coordinateSpace(name: "scroll")
            .scrollDismissesKeyboard(.interactively)
            .background(GeometryReader { geo in
                Color.clear.onAppear { viewportHeight = geo.size.height }
            })
            .onPreferenceChange(BottomOffsetKey.self) { minY in
                guard viewportHeight > 0 else { return }
                let distance = minY - viewportHeight
                // Hystérésis : le bouton apparaît nettement plus loin qu'il ne disparaît,
                // pour éviter le clignotement pendant le défilement.
                if distance < 40 {
                    autoFollow = true
                    showScrollDown = false
                } else {
                    // Pas tout en bas : la flèche reste visible jusqu'à l'arrivée en bas.
                    showScrollDown = true
                }
            }
            .overlay(alignment: .bottom) {
                if showScrollDown {
                    Button {
                        autoFollow = true
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                        Haptics.play(.navigation)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.accent))
                            .shadow(radius: 4)
                    }
                    .padding(.bottom, 14)
                    .opacity(isDragging ? 0 : 1)
                    .allowsHitTesting(!isDragging)
                    .transition(.opacity)
                    .animation(.easeOut(duration: 0.15), value: showScrollDown)
                }
            }
            .onChange(of: messages.count) { _ in
                keepBottom(proxy, animated: true)
            }
            .onChange(of: session.draft) { _ in
                keepBottom(proxy, animated: false)
            }
            .onChange(of: session.activities.count) { _ in
                keepBottom(proxy, animated: true)
            }
            .onAppear {
                autoFollow = true
                showScrollDown = false
                DispatchQueue.main.async {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    isDragging = true
                    // Glisser vers le bas = remonter dans la conversation : on arrête de suivre.
                    if value.translation.height > 0 {
                        autoFollow = false
                    }
                }
                .onEnded { _ in
                    isDragging = false
                }
        )
    }

    private func keepBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        guard autoFollow else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        } else {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    private var emptyChatState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 60)
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 86, height: 86)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.gradient)
            }
            Text("Commence une conversation…")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 20)
    }

    /// Projets où l'utilisateur peut ajouter une conversation (il doit pouvoir écrire).
    /// Le projet où la conversation se trouve déjà n'est pas proposé.
    private var addableProjects: [Project] {
        store.projects.filter { project in
            ["owner", "admin", "editor"].contains(project.role) && project.id != conversation?.projectId
        }
    }

    /// Envoie la conversation au serveur, puis crée un lien public en lecture seule.
    private func shareReadOnly() {
        Task {
            do {
                await store.pushNow()
                let url = try await store.createShareLink(conversationID)
                shareLink = SharePayload(items: [url])
            } catch {
                ToastCenter.shared.show(.error, error.localizedDescription)
            }
        }
    }

    // MARK: - Export

    private func exportAsText() {
        guard let conversation = conversation else { return }
        sharePayload = SharePayload(items: [ConversationExporter.text(conversation)])
    }

    private func exportAsPDF() {
        guard let conversation = conversation,
              let url = ConversationExporter.pdf(conversation) else {
            ToastCenter.shared.show(.error, "Export PDF impossible.")
            return
        }
        sharePayload = SharePayload(items: [url])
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
                Button {
                    Haptics.play(.navigation)
                    queue.retryNow()
                } label: {
                    if queue.isSending {
                        Label("Envoi de \(queue.count) message(s)…", systemImage: "arrow.triangle.2.circlepath")
                    } else {
                        Label("\(queue.count) en attente · Réessayer", systemImage: "wifi.exclamationmark")
                    }
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.orange)
            }
            Spacer()
            if !connectivity.isOnline {
                Label("Hors ligne", systemImage: "wifi.slash")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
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
        let s = InputSize.scale()
        return VStack(spacing: 8) {
            if !pendingImages.isEmpty || !pendingFiles.isEmpty {
                pendingPreview
            }

            HStack(alignment: .bottom, spacing: 6) {
                Button {
                    showAttachChoice = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15 * s, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34 * s, height: 34 * s)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }

                if isEditingMessage, let editingId = editingMessageId,
                   messages.contains(where: { $0.id == editingId }) {
                    TextField("Modifier le message", text: $editText, axis: .vertical)
                        .focused($inputFocused)
                        .lineLimit(1...3)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                    Button {
                        editText = ""
                        editingMessageId = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white)
                            .frame(width: 32 * s, height: 32 * s)
                            .background(Circle().fill(Color.red.opacity(0.8)))
                    }
                    Button {
                        let text = editText
                        editText = ""
                        editingMessageId = nil
                        // Le message édité est renvoyé à l'IA, qui adapte sa réponse.
                        Task { await session.editAndResend(messageId: editingId, text: text) }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14 * s, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34 * s, height: 34 * s)
                            .background(Circle().fill(Theme.accent))
                    }
                    .disabled(!canConfirmEdit)
                } else if speech.isRecording {
                    // Pendant la dictée, la zone affiche le signal capté, comme une piste audio.
                    DictationWaveform(levels: speech.levels)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                } else {
                    HStack(alignment: .bottom, spacing: 8) {
                        if !isEditingMessage {
                            modelPill
                                .padding(.leading, 8)
                                .padding(.bottom, 8)
                        }
                        TextField(t("chat.placeholder"), text: $input, axis: .vertical)
                            .focused($inputFocused)
                            .lineLimit(1...6)
                            .padding(.trailing, canScheduleInput ? 2 : 14)
                            .padding(.leading, isEditingMessage ? 14 : 0)
                            .padding(.vertical, 10)
                            .frame(minHeight: 48 * s, alignment: .leading)
                        if canScheduleInput {
                            // Programme le texte saisi (date/heure ou après la réponse en cours).
                            Button {
                                scheduleText = input
                                inputFocused = false
                                showScheduleSheet = true
                            } label: {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 14 * s, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30 * s, height: 30 * s)
                                    .background(Circle().fill(Color.white.opacity(0.1)))
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 8)
                            .padding(.bottom, 9)
                            .accessibilityLabel("Programmer le message")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))

                }

                if !isEditingMessage {
                    // Micro : démarre la dictée, puis devient un carré qui l'arrête sans envoyer.
                    Button {
                        if speech.isRecording {
                            speech.stop()
                        } else {
                            dictationBase = input
                            speech.toggle()
                        }
                        Haptics.play(.navigation)
                    } label: {
                        Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 15 * s, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34 * s, height: 34 * s)
                            .background(Circle().fill(speech.isRecording ? Color.red : Color.white.opacity(0.1)))
                    }

                    if session.busy {
                        Button {
                            Haptics.play(.warning)
                            session.stop()
                        } label: {
                            ZStack {
                                Circle().fill(Color.white.opacity(0.14))
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 13 * s, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 36 * s, height: 36 * s)
                        }
                    } else {
                        // Flèche unique : pendant la dictée, elle arrête, transcrit et envoie.
                        Button(action: sendCurrent) {
                            ZStack {
                                Circle().fill(Color.white.opacity(0.1))
                                Circle()
                                    .fill(Theme.gradient)
                                    .opacity(canSend ? 1 : 0)
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 15 * s, weight: .bold))
                                    .foregroundStyle(canSend ? Color.white : Color.secondary)
                            }
                            .frame(width: 36 * s, height: 36 * s)
                            .animation(.easeInOut(duration: 0.2), value: canSend)
                        }
                        .disabled(!canSend)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private var pendingPreview: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(pendingImages.enumerated()), id: \.offset) { index, data in
                    if let image = UIImage(data: data) {
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 62, height: 62)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            Button {
                                if pendingImages.indices.contains(index) {
                                    pendingImages.remove(at: index)
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white, .black.opacity(0.6))
                            }
                            .padding(2)
                        }
                    }
                }
                ForEach(pendingFiles) { file in
                    HStack(spacing: 6) {
                        Image(systemName: file.kind == .video ? "play.rectangle.fill" : "doc.fill")
                        Text(file.name).lineLimit(1)
                        Button {
                            pendingFiles.removeAll { $0.id == file.id }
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
            .padding(.horizontal)
        }
    }

    private func sendCurrent() {
        if speech.isRecording {
            speech.stop()
            input = composedDictation(speech.transcript)
        }
        let text = input
        let images = pendingImages
        let files = pendingFiles
        input = ""
        pendingImages = []
        pendingFiles = []
        inputFocused = false
        speech.resetTranscript()
        Task { await session.send(text, images: images, files: files) }
    }

    /// Texte de la saisie avant la dictée, suivi de ce qui vient d'être dicté.
    private func composedDictation(_ spoken: String) -> String {
        if spoken.isEmpty { return dictationBase }
        if dictationBase.isEmpty { return spoken }
        return dictationBase.hasSuffix(" ") ? dictationBase + spoken : dictationBase + " " + spoken
    }

    private var canConfirmEdit: Bool {
        let hasText = !editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let original = messages.first(where: { $0.id == editingMessageId })
        let hasAttachments = !(original?.images ?? []).isEmpty || !(original?.files ?? []).isEmpty
        return hasText || hasAttachments
    }

    private func insertPrompt(_ prompt: SavedPrompt) {
        if input.isEmpty {
            input = prompt.text
        } else {
            input += (input.hasSuffix(" ") || input.hasSuffix("\n")) ? prompt.text : " " + prompt.text
        }
    }

    private var chatLockOverlay: some View {
        ZStack {
            Rectangle().fill(Theme.backgroundGradient).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.gradient)
                Text("Conversation verrouillée")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Button {
                    Task { await unlockChat() }
                } label: {
                    Label("Déverrouiller", systemImage: "faceid")
                }
                .buttonStyle(GradientCapsuleButtonStyle())
                .frame(maxWidth: 240)
            }
        }
    }

    private func unlockChat() async {
        if await ChatLock.authenticate() {
            chatLocked = false
        }
    }

    /// Ajoute des photos, vidéos (photothèque) à la saisie, dans la limite de 4 éléments.
    private func loadItems(_ items: [PhotosPickerItem]) async {
        let room = max(0, 4 - pendingImages.count - pendingFiles.count)
        for item in items.prefix(room) {
            let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            if isVideo {
                if let movie = try? await item.loadTransferable(type: PickedMovie.self),
                   let saved = AttachmentStore.save(from: movie.url, name: "Vidéo", kind: .video) {
                    await MainActor.run { pendingFiles.append(saved) }
                    try? FileManager.default.removeItem(at: movie.url)
                }
            } else if let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpeg = image.syntaxJPEG(maxDimension: 1400) {
                await MainActor.run { pendingImages.append(jpeg) }
            }
        }
        await MainActor.run { photoItems = [] }
    }

    /// Fichier choisi dans Fichiers : image, vidéo, ou document texte (son contenu
    /// est alors joint au message pour que l'IA puisse le lire).
    private func handleFileResult(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            ToastCenter.shared.show(.error, "Impossible d'ouvrir ce fichier.")
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()

        if ["jpg", "jpeg", "png", "heic", "gif", "webp"].contains(ext),
           let data = try? Data(contentsOf: url),
           let image = UIImage(data: data),
           let jpeg = image.syntaxJPEG(maxDimension: 1400) {
            pendingImages.append(jpeg)
            ToastCenter.shared.show(.success, "Photo ajoutée")
            return
        }

        if ["mp4", "mov", "avi", "mkv", "m4v"].contains(ext) {
            guard let saved = AttachmentStore.save(from: url, name: name, kind: .video) else {
                ToastCenter.shared.show(.error, "Vidéo illisible.")
                return
            }
            pendingFiles.append(saved)
            ToastCenter.shared.show(.success, "Vidéo ajoutée")
            return
        }

        guard let saved = AttachmentStore.save(from: url, name: name, kind: .document) else {
            ToastCenter.shared.show(.error, "Fichier illisible.")
            return
        }
        pendingFiles.append(saved)
        if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
            let clipped = String(text.prefix(20_000))
            input = "Contenu du fichier \(name) :\n```\n\(clipped)\n```"
        }
        ToastCenter.shared.show(.success, "Fichier ajouté")
    }

    // MARK: - Bulles

    /// Bulle d'activité et de réponse en cours de génération.
    private var liveBubble: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Ligne d'état en haut : « Réflexion... » qui s'écrit, dépliable pour voir la réflexion en direct.
            ThinkingLine(live: true, activity: session.activity, thinking: session.thinking,
                         lines: session.activities, duration: nil)
            // Les morceaux déjà écrits, dans l'ordre, avec les lignes d'activité au milieu.
            ForEach(Array(session.segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let value):
                    MarkdownView(text: value)
                        .font(AIFont.current.font(size: 16))
                case .activity:
                    // Pendant la réflexion, les étapes sont dans la grande ligne du haut (ses enfants).
                    EmptyView()
                }
            }
            if !session.draft.isEmpty {
                StreamingText(text: session.draft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Réponse en plusieurs morceaux : texte, activité, texte… dans l'ordre réel.
    @ViewBuilder
    private func segmentedContent(_ message: DisplayMessage, _ segments: [MessageSegment]) -> some View {
        let firstActivity = segments.firstIndex { segment in
            if case .activity = segment { return true }
            return false
        }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                switch segment {
                case .text(let value):
                    textContent(textCopy(message, value))
                case .activity(let id):
                    if let line = message.activities?.first(where: { $0.id == id }) {
                        let isFirst = index == firstActivity
                        ThinkingLine(live: false, activity: nil,
                                     thinking: isFirst ? (message.thinking ?? "") : "",
                                     lines: [line],
                                     duration: isFirst ? message.thinkingSeconds : nil)
                    }
                }
            }
        }
    }

    private func textCopy(_ message: DisplayMessage, _ value: String) -> DisplayMessage {
        var copy = message
        copy.text = value
        return copy
    }

    /// Bouton modèle : affiché dans la zone de texte, en bas à droite.
    private var modelPill: some View {
        Button {
            showModelPicker = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                Text(currentModelLabel)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Nom court du modèle affiché dans la pilule (sans la version Ollama).
    private var currentModelLabel: String {
        let name = ChosenModel.current ?? catalog.defaultModel ?? "Modèle"
        return name.components(separatedBy: ":").first ?? name
    }

    /// Images ou vidéos jointes : seuls les modèles de vision peuvent les lire.
    private var needsVision: Bool {
        !pendingImages.isEmpty || pendingFiles.contains { $0.kind == .video }
    }

    /// La ligne de réflexion n'apparaît que si le modèle a réfléchi ou utilisé un outil.
    private func hasActivity(_ message: DisplayMessage) -> Bool {
        if message.thinking != nil { return true }
        return (message.activities ?? []).contains { line in
            line.subLines.contains { $0.label.hasPrefix("Outil appelé") }
        }
    }

    private func activitySection(_ lines: [ActivityLine], live: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(lines) { line in
                ActivityLineView(line: line, isLive: live && line.id == lines.last?.id)
            }
        }
        .padding(.leading, 2)
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        let isQueued = message.role == .user && pendingMessageIDs.contains(message.id)
        return VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 3) {
            HStack(alignment: .top) {
                if message.role == .user { Spacer(minLength: 40) }

                VStack(alignment: .leading, spacing: 8) {
                    attachmentsRow(message)
                    if let segments = message.segments, message.role == .assistant, !segments.isEmpty {
                        segmentedContent(message, segments)
                    } else {
                        if message.role == .assistant, hasActivity(message) {
                            ThinkingLine(live: false, activity: nil, thinking: message.thinking ?? "",
                                         lines: message.activities ?? [], duration: message.thinkingSeconds)
                        }
                        if !message.text.isEmpty {
                            textContent(message)
                        }
                    }
                    if message.edited {
                        Text("modifié")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if isQueued {
                        Label("En attente", systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if editingMessageId == message.id {
                        Label("Modification", systemImage: "pencil")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                    }
                }
                // Seul le message de l'utilisateur est dans une bulle : la réponse de l'IA
                // et ses lignes d'activité s'affichent directement, sans cadre.
                .padding(message.role == .user ? 12 : 0)
                .background {
                    if message.role == .user {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Theme.accent.opacity(isQueued ? 0.12 : 0.30))
                            .overlay {
                                if editingMessageId == message.id {
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(Color.blue, lineWidth: 1.5)
                                }
                            }
                    }
                }
                // Message en attente d'envoi : contour en pointillés.
                .overlay {
                    if isQueued {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(
                                Color.orange,
                                style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                            )
                    }
                }

                if message.role == .assistant { Spacer(minLength: 40) }
            }

            if !isEditingMessage {
                actionBar(message)
            }
        }
        .contextMenu {
            if message.role == .user {
                Button {
                    startEditing(message)
                } label: {
                    Label("Modifier", systemImage: "pencil")
                }
                Button {
                    copy(message.text)
                } label: {
                    Label("Copier", systemImage: "doc.on.doc")
                }
            } else {
                Button {
                    copy(message.text)
                } label: {
                    Label("Copier", systemImage: "doc.on.doc")
                }
                Button {
                    Haptics.play(.navigation)
                    Speaker.speak(message.text)
                } label: {
                    Label("Lire à voix haute", systemImage: "speaker.wave.2")
                }
            }
        }
    }

    @ViewBuilder
    private func textContent(_ message: DisplayMessage) -> some View {
        if message.role == .assistant {
            MarkdownView(text: message.text)
                .font(AIFont.current.font(size: 16))
                .textSelection(.enabled)
        } else {
            Text(message.text)
        }
    }

    /// Photos cliquables (ouvrent la visionneuse) et fichiers joints.
    @ViewBuilder
    private func attachmentsRow(_ message: DisplayMessage) -> some View {
        let images = message.images ?? []
        let files = message.files ?? []
        if !images.isEmpty || !files.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !images.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(images.enumerated()), id: \.offset) { index, data in
                            if let image = UIImage(data: data) {
                                Button {
                                    viewing = AttachmentEntry(
                                        id: "\(message.id)-\(index)",
                                        name: "Photo",
                                        kind: .image(image)
                                    )
                                } label: {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 130, height: 130)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                ForEach(files) { file in
                    if file.kind == .video {
                        Button {
                            viewing = entry(for: file)
                        } label: {
                            VideoThumbnailView(url: AttachmentStore.url(for: file))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            viewing = entry(for: file)
                        } label: {
                            Label(file.name, systemImage: "doc.fill")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        if let name = message.fileName {
            Label(name, systemImage: "doc.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func startEditing(_ message: DisplayMessage) {
        editingMessageId = message.id
        editText = message.text
        inputFocused = true
    }

    private func actionBar(_ message: DisplayMessage) -> some View {
        HStack(spacing: 8) {
            if !message.text.isEmpty {
                Button {
                    copy(message.text)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12))
                }
            }
            if message.role == .user {
                Button {
                    startEditing(message)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                }
            } else {
                if !message.text.isEmpty {
                    Button {
                        Haptics.play(.navigation)
                        Speaker.speak(message.text)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                            .font(.system(size: 12))
                    }
                }
                Button {
                    Task { await session.regenerate(messageId: message.id) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12))
                }
                .disabled(session.busy)
            }
        }
        .buttonStyle(ActionButtonStyle())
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

/// Animation de génération : le mot « Syntax » qui pulse aux couleurs de l'app.
struct SyntaxAnimation: View {
    @State private var glow = false

    var body: some View {
        Text("Syntax")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.gradient)
            .opacity(glow ? 1 : 0.35)
            .scaleEffect(glow ? 1.04 : 0.96)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: glow)
            .onAppear { glow = true }
    }
}

/// Ligne d'état de la réponse, en haut du message. Pendant la génération : « Réflexion... »
/// qui s'écrit en style terminal, avec un spinner. Une fois finie : une ligne discrète
/// « A réfléchi 4 s · 1 outil utilisé ». Un tap la déplie : réflexion (en direct) et étapes.
struct ThinkingLine: View {
    let live: Bool
    let activity: String?
    let thinking: String
    let lines: [ActivityLine]
    let duration: Double?
    @State private var expanded = false

    init(live: Bool, activity: String?, thinking: String, lines: [ActivityLine], duration: Double?) {
        self.live = live
        self.activity = activity
        self.thinking = thinking
        self.lines = lines
        self.duration = duration
        // Pendant la réflexion : replié. Une fois la réponse donnée : déplié.
        _expanded = State(initialValue: !live)
    }

    private var toolCount: Int {
        lines.reduce(0) { total, line in
            total + line.subLines.filter { $0.label.hasPrefix("Outil appelé") }.count
        }
    }

    /// Une seule ligne : « A réfléchi N s » pour la réflexion finie, sinon le nom de l'étape.
    private var summary: String {
        if let duration {
            return "A réfléchi \(max(1, Int(duration.rounded()))) s"
        }
        return lines.first?.label ?? "Activité"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    if live {
                        SyntaxTypingAnimation(activity: activity, size: 12)
                    } else {
                        Text(summary)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                detailView
                    .transition(.opacity)
            }
        }
    }

    private var detailView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !thinking.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(thinking)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("reasoningEnd")
                    }
                    .frame(maxHeight: 160)
                    .onChange(of: thinking) { _ in
                        if live {
                            proxy.scrollTo("reasoningEnd", anchor: .bottom)
                        }
                    }
                }
            }
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                TreeNode(isLast: index == lines.count - 1) {
                    ActivityLineView(line: line, isLive: live && line.id == lines.last?.id)
                }
            }
        }
        .padding(.leading, 18)
    }
}

/// Une étape de la chronologie : un trait vertical à gauche la relie à la suivante.
struct TreeNode<Content: View>: View {
    let isLast: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(width: 1)
                .frame(maxHeight: isLast ? 12 : .infinity)
            content()
        }
    }
}

/// Texte de la réponse en cours d'écriture. Le curseur est un caractère de la phrase
/// même : il s'affiche juste après le dernier mot écrit, et clignote.
struct StreamingText: View {
    let text: String

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.4)) { context in
            let on = Int(context.date.timeIntervalSinceReferenceDate * 2.5) % 2 == 0
            MarkdownView(text: on ? text + "▌" : text + " ")
                .font(AIFont.current.font(size: 16))
        }
    }
}

/// Boutons d'action sous les messages : zone de clic généreuse, contour pour les distinguer.
struct ActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 40, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

/// Curseur blanc qui clignote pendant l'écriture de la réponse.
struct BlinkingCursor: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.4)) { context in
            let on = Int(context.date.timeIntervalSinceReferenceDate * 2.5) % 2 == 0
            Rectangle()
                .fill(Color.primary)
                .frame(width: 8, height: 16)
                .opacity(on ? 1 : 0)
        }
    }
}

/// Ligne d'activité pliable ; ses sous-lignes apparaissent au dépliage, dans une
/// zone qui défile (elle suit automatiquement la dernière sous-ligne reçue).
struct ActivityLineView: View {
    let line: ActivityLine
    /// Ligne en cours de génération : dépliée automatiquement.
    var isLive: Bool = false
    @State private var expanded = false

    private static let maxScrollHeight: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text(line.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if line.subLines.count > 1 {
                        Text("\(line.subLines.count)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded && !line.subLines.isEmpty {
                subLinesList
                    .transition(.opacity)
            }
        }
        .onAppear { if isLive { expanded = true } }
        .onChange(of: isLive) { live in
            // Quand la ligne n'est plus la ligne en cours, elle se replie.
            if !live { withAnimation(.easeInOut(duration: 0.2)) { expanded = false } }
            else { withAnimation(.easeInOut(duration: 0.2)) { expanded = true } }
        }
    }

    private var subLinesList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(line.subLines) { sub in
                        HStack(spacing: 6) {
                            Image(systemName: sub.icon ?? "smallcircle.filled.circle")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                            Text(sub.label)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        .id(sub.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(CGFloat(line.subLines.count) * 17, Self.maxScrollHeight))
            .padding(.leading, 24)
            .overlay(alignment: .leading) {
                // Trait qui relie les détails à leur étape.
                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1)
                    .padding(.leading, 11)
            }
            .onChange(of: line.subLines.count) { _ in
                guard let last = line.subLines.last else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onAppear {
                if let last = line.subLines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }
}

extension UIImage {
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

/// Animation de réflexion, style terminal. « $ Syntax... » s'écrit lettre par lettre
/// une seule fois ; ensuite, la ligne d'activité en cours prend la place
/// (« Réflexion... », « Recherche web... »…) et change avec l'activité.
/// Sans activité (écran de chargement), « Syntax... » reste affiché, curseur clignotant.
struct SyntaxTypingAnimation: View {
    var activity: String? = nil
    var size: CGFloat = 13
    /// Sans activité, « Syntax... » recommence en boucle (écran de chargement).
    var loop: Bool = false

    private static let word = Array("Syntax...")
    private static let syntaxCharDelay = 0.15
    private static let syntaxHold = 0.5
    private static let labelCharDelay = 0.1
    /// Pause, une fois l'activité écrite, avant qu'elle recommence.
    private static let labelPause = 0.8

    @State private var appeared = Date()
    @State private var labelStarted = Date()

    /// « Réflexion… » -> « Réflexion... »
    private var labelChars: [Character]? {
        guard var text = activity?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        while text.hasSuffix("…") || text.hasSuffix(".") {
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespaces)
        }
        return text.isEmpty ? nil : Array(text + "...")
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05)) { context in
            let now = context.date
            let syntaxEnd = Double(Self.word.count) * Self.syntaxCharDelay + Self.syntaxHold
            let sinceStart = now.timeIntervalSince(appeared)
            let cursorVisible = Int(now.timeIntervalSinceReferenceDate * 2.5) % 2 == 0

            // « Syntax... » d'abord, une seule fois.
            let shown: String = {
                if sinceStart < syntaxEnd || labelChars == nil {
                    let elapsed = (labelChars == nil && loop)
                        ? sinceStart.truncatingRemainder(dividingBy: syntaxEnd + Self.labelPause)
                        : sinceStart
                    let typed = min(Self.word.count, Int(elapsed / Self.syntaxCharDelay))
                    return String(Self.word.prefix(typed))
                }
                // Puis l'activité en cours, écrite lettre par lettre.
                let chars = labelChars ?? []
                let since = max(0, now.timeIntervalSince(max(labelStarted, appeared.addingTimeInterval(syntaxEnd))))
                // Écriture, pause, puis on recommence depuis le début, en boucle.
                let cycle = Double(chars.count) * Self.labelCharDelay + Self.labelPause
                let position = cycle > 0 ? since.truncatingRemainder(dividingBy: cycle) : 0
                let typed = min(chars.count, Int(position / Self.labelCharDelay))
                return String(chars.prefix(typed))
            }()

            HStack(spacing: 0) {
                Text("$ ")
                    .foregroundStyle(.secondary)
                Text(shown)
                    .foregroundStyle(Theme.gradient)
                Rectangle()
                    .fill(Theme.accent)
                    .frame(width: size * 0.55, height: size)
                    .opacity(cursorVisible ? 1 : 0)
                    .padding(.leading, 2)
            }
            .font(.system(size: size, weight: .bold, design: .monospaced))
        }
        .onAppear {
            appeared = Date()
            labelStarted = Date()
        }
        .onChange(of: activity) { _ in
            labelStarted = Date()
        }
    }
}

/// Effet « réponse terminée » : une lueur dégradée qui s'estompe en 1,4 s
/// quand la réponse s'affiche à la fin du streaming.
struct SettleGlow: ViewModifier {
    let active: Bool
    @State private var glow: Double = 0

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.gradient, lineWidth: 1.5)
                    .opacity(glow)
            )
            .shadow(color: Theme.accent.opacity(glow * 0.45), radius: 10)
            .scaleEffect(1 + glow * 0.01)
            .onAppear {
                guard active else { return }
                glow = 1
                withAnimation(.easeOut(duration: 1.4)) { glow = 0 }
            }
    }
}

/// Feuille de programmation d'un message : à une date/heure choisie, ou juste
/// après la fin de la réponse en cours.
private struct ScheduleMessageSheet: View {
    @ObservedObject var session: ChatSession
    let text: String
    let onScheduled: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var mode = "at"
    @State private var date = Date().addingTimeInterval(3600)
    @State private var sending = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Message") {
                    Text(text)
                        .font(.system(size: 15))
                        .lineLimit(5)
                }
                Section("Quand envoyer") {
                    Picker("Quand", selection: $mode) {
                        Text("À une date").tag("at")
                        Text("Après la réponse").tag("after")
                    }
                    .pickerStyle(.segmented)

                    if mode == "at" {
                        DatePicker(
                            "Date et heure",
                            selection: $date,
                            in: Date()...Date.distantFuture,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    } else {
                        Text("Le message partira juste après la fin de la réponse en cours (ou tout de suite s'il n'y en a pas).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    Button {
                        schedule()
                    } label: {
                        HStack {
                            Spacer()
                            if sending {
                                ProgressView()
                            } else {
                                Text("Programmer")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(sending)
                }
            }
            .navigationTitle("Programmer le message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
    }

    private func schedule() {
        guard !sending else { return }
        sending = true
        errorText = nil
        let modeToSend = mode
        let sendAt = mode == "at" ? date : nil
        Task { @MainActor in
            do {
                _ = try await session.schedule(text: text, mode: modeToSend, sendAt: sendAt)
                sending = false
                onScheduled()
                dismiss()
            } catch {
                sending = false
                errorText = error.localizedDescription
            }
        }
    }
}

/// Liste des messages programmés de la conversation, avec annulation.
private struct ScheduledMessagesSheet: View {
    @ObservedObject var session: ChatSession
    @Environment(\.dismiss) private var dismiss

    @State private var cancellingId: String?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if session.scheduled.isEmpty {
                    Text("Aucun message programmé.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(session.scheduled) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.status == "sent" ? "checkmark.circle.fill" : "clock")
                                .foregroundStyle(item.isActive ? Theme.accent : Color.secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.text)
                                    .font(.system(size: 15))
                                    .lineLimit(3)
                                Text(subtitle(for: item))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let error = item.error, item.status == "failed" {
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer(minLength: 4)
                            if item.isActive {
                                Button(cancellingId == item.id ? "…" : "Annuler") {
                                    cancel(item)
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                                .buttonStyle(.plain)
                                .disabled(cancellingId != nil)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .navigationTitle("Messages programmés")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .task {
                await session.loadScheduled()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard !Task.isCancelled else { break }
                    await session.loadScheduled()
                }
            }
        }
    }

    private func subtitle(for item: ScheduledMessage) -> String {
        switch item.status {
        case "sent":
            if let sent = ScheduledDate.date(from: item.sentAt) {
                return "Envoyé le \(Self.dateFormatter.string(from: sent))"
            }
            return "Envoyé"
        case "failed":
            return "Échec"
        case "cancelled":
            return "Annulé"
        case "running":
            return item.mode == "after" ? "Après la réponse en cours…" : "Envoi en cours…"
        default:
            if item.mode == "after" { return "Après la réponse en cours" }
            if let when = ScheduledDate.date(from: item.sendAt) {
                return "Prévu le \(Self.dateFormatter.string(from: when))"
            }
            return "En attente"
        }
    }

    private func cancel(_ item: ScheduledMessage) {
        guard cancellingId == nil else { return }
        cancellingId = item.id
        errorText = nil
        Task { @MainActor in
            do {
                _ = try await session.cancelScheduled(item.id)
                cancellingId = nil
                Haptics.play(.warning)
                ToastCenter.shared.show(.info, "Message programmé annulé")
            } catch {
                cancellingId = nil
                errorText = error.localizedDescription
            }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
