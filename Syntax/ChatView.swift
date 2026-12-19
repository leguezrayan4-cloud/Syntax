import SwiftUI
import UIKit

/// Écran principal : en-tête avec le nom de la conversation, messages, file d'attente,
/// lecture vocale, saisie et dictée avec forme d'onde (comme l'ancienne version).
struct MainView: View {
    @ObservedObject var app: AppModel
    @StateObject private var vm = ChatViewModel()
    @StateObject private var speech = SpeechOutput()
    @ObservedObject private var dictation = SpeechService.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSizeRaw = TextSizeOption.system.rawValue

    @State private var showDrawer = false
    @State private var showSettings = false
    @State private var showPDFShare = false
    @State private var pdfURL: URL?
    @AppStorage("tutorialSeen") private var tutorialSeen = false
    @State private var showMemory = false
    @State private var showTrash = false
    @State private var showSearch = false
    @State private var searchTarget: UUID?

    @State private var editingMessageID: UUID?
    @State private var editText = ""
    @State private var dictationBase = ""
    @FocusState private var inputFocused: Bool

    @State private var textPrompt: TextPrompt?
    @State private var promptText = ""
    @State private var showDeleteConfirm = false

    private enum TextPrompt: Equatable, Identifiable {
        case rename, newProject
        var id: String {
            switch self {
            case .rename: return "rename"
            case .newProject: return "newProject"
            }
        }
    }

    private var aiFont: AIFont { AIFont(rawValue: aiFontRaw) ?? .nunito }
    private var textSize: TextSizeOption { TextSizeOption(rawValue: textSizeRaw) ?? .system }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                messagesList
                if !vm.queue.isEmpty { queueBar }
                if speech.speakingID != nil { speakBar }
                if let err = vm.errorText { errorBar(err) }
                inputBar
            }

            if showDrawer {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = false }
                    }
                SidebarView(
                    vm: vm,
                    app: app,
                    onClose: {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = false }
                    },
                    onSettings: {
                        showSettings = true
                    },
                    onMemory: {
                        showMemory = true
                    },
                    onTrash: {
                        showTrash = true
                    }
                )
                .frame(width: 312)
                .transition(.move(edge: .leading))
                .zIndex(2)
            }
            if showSearch {
                ChatSearchPanel(
                    messages: vm.messages,
                    onPick: { id in
                        showSearch = false
                        searchTarget = nil
                        DispatchQueue.main.async { searchTarget = id }
                    },
                    onClose: { showSearch = false }
                )
                .zIndex(3)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showDrawer)
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { v in
                    if !showDrawer && v.translation.width > 90 && abs(v.translation.height) < 70 {
                        withAnimation(.easeOut(duration: 0.2)) { showDrawer = true }
                    }
                }
        )
        .task {
            await vm.refreshAll(silent: false)
            await vm.restoreLastChatIfNeeded()
            // Actualisation silencieuse en arrière-plan + envoi automatique de la file d'attente.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { break }
                // On lit l'état réel de l'app (la valeur capturée de scenePhase peut être ancienne).
                if UIApplication.shared.applicationState == .active {
                    if !vm.queue.isEmpty && !vm.isWriting { await vm.drain() }
                    await vm.refreshAll(silent: true)
                }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                // Raccourci Siri « Nouvelle conversation » : ouvre un chat vide.
                if UserDefaults.standard.bool(forKey: "pendingNewChat") {
                    UserDefaults.standard.set(false, forKey: "pendingNewChat")
                    if !vm.isWriting { vm.newChat() }
                }
                if !vm.queue.isEmpty && !vm.isWriting {
                    Task { await vm.drain() }
                }
                Task {
                    await vm.refreshAll(silent: true)
                    await vm.resumeIfRunning()
                }
            } else if phase == .background {
                dictation.stop()
                speech.stop()
            }
        }
        .onDisappear {
            dictation.stop()
            speech.stop()
        }
        .onChange(of: dictation.transcript) { value in
            // Le texte dicté remplace la partie en cours, sans dupliquer ce qui était déjà écrit.
            guard dictation.isRecording else { return }
            vm.input = composedDictation(value)
        }
        .alert(promptTitle, isPresented: promptPresented) {
            TextField(promptPlaceholder, text: $promptText)
            Button(promptConfirmTitle) { confirmTextPrompt() }
            Button("Annuler", role: .cancel) { textPrompt = nil }
        } message: {
            Text(promptMessage)
        }
        .confirmationDialog("Supprimer cette conversation ?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                Haptics.play(.warning)
                Task { await vm.deleteCurrent() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Elle sera placée dans la corbeille pendant 30 jours.")
        }
        .sheet(isPresented: $showPDFShare) {
            ShareSheet(items: pdfURL.map { [$0] } ?? [])
        }
        .sheet(isPresented: Binding(
            get: { !tutorialSeen },
            set: { if !$0 { tutorialSeen = true } }
        )) {
            TutorialView(onDone: { tutorialSeen = true })
        }
        .sheet(isPresented: $showSettings) { SettingsView(app: app) }
        .sheet(isPresented: $showMemory) { MemoryView() }
        .sheet(isPresented: $showTrash) { TrashView(vm: vm) }
    }

    // MARK: - Invite de texte (renommer / nouveau projet)

    private var promptPresented: Binding<Bool> {
        Binding(
            get: { textPrompt != nil },
            set: { if !$0 { textPrompt = nil } }
        )
    }

    private var promptTitle: String {
        textPrompt == .newProject ? "Nouveau projet" : "Renommer la conversation"
    }

    private var promptPlaceholder: String {
        textPrompt == .newProject ? "Nom du projet" : "Titre de la conversation"
    }

    private var promptConfirmTitle: String {
        textPrompt == .newProject ? "Créer et ajouter" : "Enregistrer"
    }

    private var promptMessage: String {
        textPrompt == .newProject ? "Le chat courant sera rangé dans ce projet." : "Choisis un titre court pour retrouver cette conversation."
    }

    private func confirmTextPrompt() {
        guard let prompt = textPrompt else { return }
        let value = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        textPrompt = nil
        guard !value.isEmpty else { return }
        Haptics.play(.navigation)
        switch prompt {
        case .rename:
            Task { await vm.renameCurrent(to: value) }
        case .newProject:
            Task { await vm.createProjectAndAddCurrent(name: value) }
        }
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                inputFocused = false
                dismissKeyboard()
                withAnimation(.easeOut(duration: 0.2)) { showDrawer.toggle() }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Term.text)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Ouvrir le panneau des conversations")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(vm.displayTitle)
                        .font(Term.mono(15))
                        .fontWeight(.semibold)
                        .foregroundColor(Term.text)
                        .lineLimit(1)
                    if vm.currentIsLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Term.accent)
                    }
                    if vm.currentIsPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Term.accent)
                    }
                }
                if let projectName = vm.projectName(vm.currentProjectID) {
                    Text(projectName)
                        .font(Term.mono(10))
                        .foregroundColor(Term.accent)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                guard !vm.isWriting else { return }
                editingMessageID = nil
                editText = ""
                vm.input = ""
                inputFocused = false
                Haptics.play(.navigation)
                vm.newChat()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(vm.isWriting ? Term.muted.opacity(0.45) : Term.muted)
                    .frame(width: 30, height: 32)
            }
            .disabled(vm.isWriting)
            .accessibilityLabel("Nouvelle conversation")

            if vm.canManageCurrent {
            Menu {
                headerMenu
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(vm.canManageCurrent ? Term.text : Term.muted.opacity(0.5))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options de la conversation")
            } else {
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(Term.muted)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Paramètres")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Term.panel.ignoresSafeArea(.container, edges: .top))
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .bottom)
    }

    @ViewBuilder
    private var headerMenu: some View {
        Button {
            showSearch = true
        } label: {
            Label("Rechercher dans le chat", systemImage: "magnifyingglass")
        }
        Button {
            Task { await vm.togglePinCurrent() }
        } label: {
            Label(vm.currentIsPinned ? "Désépingler" : "Épingler",
                  systemImage: vm.currentIsPinned ? "pin.slash" : "pin")
        }
        Button {
            Task { await vm.toggleLockCurrent() }
        } label: {
            Label(vm.currentIsLocked ? "Déverrouiller le chat" : "Verrouiller le chat",
                  systemImage: vm.currentIsLocked ? "lock.open" : "lock")
        }
        Button {
            promptText = vm.displayTitle
            textPrompt = .rename
        } label: {
            Label("Renommer", systemImage: "pencil")
        }
        Menu {
            if vm.projects.isEmpty {
                Text("Aucun projet disponible")
            }
            ForEach(vm.projects) { project in
                Button {
                    Task { await vm.setCurrentProject(project.id) }
                } label: {
                    Label(project.name, systemImage: vm.currentProjectID == project.id ? "checkmark.circle.fill" : "folder")
                }
            }
            if vm.currentProjectID != nil {
                Divider()
                Button {
                    Task { await vm.setCurrentProject(nil) }
                } label: {
                    Label("Retirer du projet", systemImage: "folder.badge.minus")
                }
            }
            Divider()
            Button {
                promptText = ""
                textPrompt = .newProject
            } label: {
                Label("Nouveau projet…", systemImage: "folder.badge.plus")
            }
        } label: {
            Label("Ajouter à un projet", systemImage: "folder.badge.plus")
        }
        Divider()
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
    }

    // MARK: - Messages

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if vm.messages.isEmpty {
                        emptyState
                    }
                    ForEach(vm.messages) { msg in
                        MessageView(
                            message: msg,
                            aiFont: aiFont,
                            scale: textSize.scale,
                            showCursor: vm.isWriting && msg.id == vm.streamingID && msg.role == "assistant",
                            speaking: speech.speakingID == msg.id,
                            busy: vm.isWriting,
                            isEditing: editingMessageID == msg.id,
                            onCopy: { copyMessage(msg.text) },
                            onEdit: { startEditing(msg) },
                            onRetry: {
                                Haptics.play(.navigation)
                                Task { await vm.retry(messageID: msg.id) }
                            },
                            onSpeak: { toggleSpeak(msg) },
                            onToggleReasoning: { toggleReasoning(msg.id) }
                        )
                        .id(msg.id)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { dismissKeyboard() }
            .onChange(of: vm.messages.last?.text) { _ in scrollToBottom(proxy) }
            .onChange(of: vm.messages.last?.reasoning) { _ in scrollToBottom(proxy) }
            .onChange(of: streamingText) { _ in scrollToBottom(proxy) }
            .onChange(of: streamingReasoning) { _ in scrollToBottom(proxy) }
            .onChange(of: vm.streamingID) { _ in scrollToBottom(proxy) }
            .onChange(of: vm.messages.count) { _ in scrollToBottom(proxy) }
            .onChange(of: searchTarget) { id in
                if let id { withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private var streamingText: String? {
        guard let id = vm.streamingID else { return nil }
        return vm.messages.first { $0.id == id }?.text
    }

    private var streamingReasoning: String? {
        guard let id = vm.streamingID else { return nil }
        return vm.messages.first { $0.id == id }?.reasoning
    }

    /// Fait défiler vers la réponse en cours de streaming si elle existe (même
    /// lorsqu'un message mis en file d'attente la suit), sinon vers le dernier message.
    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let id = vm.streamingID ?? vm.messages.last?.id else { return }
        proxy.scrollTo(id, anchor: .bottom)
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image("SyntaxLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text("$ par quoi on commence ?")
                .font(Term.mono(14))
                .foregroundColor(Term.muted)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Starters.all, id: \.self) { starter in
                    Button {
                        Haptics.play(.navigation)
                        vm.input = starter
                        vm.send()
                    } label: {
                        Text(starter)
                            .font(Term.mono(12))
                            .foregroundColor(Term.text)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Term.panelElevated))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Term.accent.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            if let projectName = vm.projectName(vm.currentProjectID) {
                Label("Nouveau chat dans le projet « \(projectName) »", systemImage: "folder")
                    .font(Term.mono(12))
                    .foregroundColor(Term.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
    }


    private func toggleReasoning(_ id: UUID) {
        guard let i = vm.messages.firstIndex(where: { $0.id == id }) else { return }
        vm.messages[i].reasoningExpanded.toggle()
        Haptics.play(.navigation)
    }

    private func copyMessage(_ text: String) {
        UIPasteboard.general.string = text
        ToastCenter.shared.show(.success, "Copié")
        Haptics.play(.success)
    }

    private func startEditing(_ message: Message) {
        guard !vm.isWriting, message.role == "user" else { return }
        if dictation.isRecording { dictation.stop() }
        editingMessageID = message.id
        vm.input = message.text
        inputFocused = true
        Haptics.play(.navigation)
    }

    private func toggleSpeak(_ message: Message) {
        guard !message.text.isEmpty else { return }
        if speech.speakingID == message.id {
            speech.stop()
        } else {
            speech.speak(message.text, id: message.id)
            Haptics.play(.navigation)
        }
    }

    // MARK: - File d'attente

    private var queueBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Term.accent)
            Text("\(vm.queue.count) message\(vm.queue.count > 1 ? "s" : "") en attente")
                .font(Term.mono(12))
                .foregroundColor(Term.accent)
            Spacer()
            Button("Réessayer") {
                Haptics.play(.navigation)
                Task { await vm.drain(force: true) }
            }
            .font(Term.mono(12))
            .foregroundColor(vm.isWriting ? Term.muted : Term.text)
            .disabled(vm.isWriting)
            Button("Effacer") {
                Haptics.play(.warning)
                vm.clearQueue()
            }
            .font(Term.mono(12))
            .foregroundColor(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.panelElevated)
    }

    // MARK: - Lecture vocale

    private var speakBar: some View {
        HStack(spacing: 18) {
            HStack(spacing: 7) {
                Image(systemName: speech.paused ? "pause.circle.fill" : "speaker.wave.2.fill")
                    .foregroundColor(Term.accent)
                Text(speech.paused ? "Lecture en pause" : "Lecture à voix haute…")
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
            }
            Spacer()
            Button { speech.togglePause() } label: {
                Image(systemName: speech.paused ? "play.fill" : "pause.fill")
                    .foregroundColor(Term.accent)
                    .frame(width: 28, height: 28)
            }
            Button { speech.stop() } label: {
                Image(systemName: "stop.fill")
                    .foregroundColor(Term.text)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Term.panel)
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .top)
    }

    // MARK: - Erreur

    private func errorBar(_ err: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(Term.danger)
            Text(err)
                .font(Term.mono(12))
                .foregroundColor(Term.danger)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if vm.queue.isEmpty && !vm.isWriting && !vm.messages.isEmpty {
                Button("Réessayer") {
                    Haptics.play(.navigation)
                    Task { await vm.retryLast() }
                }
                .font(Term.mono(12))
                .foregroundColor(Term.accent)
            }
            Button {
                vm.errorText = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Term.muted)
                    .frame(width: 22, height: 22)
            }
            .accessibilityLabel("Masquer l'erreur")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.danger.opacity(0.08))
        .overlay(Rectangle().fill(Term.danger.opacity(0.25)).frame(height: 1), alignment: .top)
    }

    // MARK: - Saisie et dictée

    private var inputBar: some View {
        let scale = textSize.scale
        return VStack(spacing: 6) {
            if let err = dictation.errorText {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(err)
                        .font(Term.mono(11))
                    Spacer()
                }
                .foregroundColor(.orange)
                .padding(.horizontal, 4)
            }
            if editingMessageID != nil {
                editHintBar(scale)
            }
            normalInputBar(scale)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Term.panel.ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .top)
    }

    private func normalInputBar(_ scale: CGFloat) -> some View {
        if vm.currentIsReadOnly { return AnyView(readOnlyNotice) }
        return AnyView(normalInputBarContent(scale))
    }

    private var readOnlyNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye")
                .font(.system(size: 12, weight: .semibold))
            Text("Lecture seule : ce projet est partagé avec toi en lecture.")
                .font(Term.mono(12))
        }
        .foregroundColor(Term.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Term.panelElevated))
    }

    private func normalInputBarContent(_ scale: CGFloat) -> some View {
        let hasText = !vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSend = hasText || dictation.isRecording
        return HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                if dictation.isRecording {
                    // Pendant la dictée, la zone affiche le signal capté, comme une piste audio.
                    DictationWaveform(levels: dictation.levels)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("$")
                        .font(Term.mono(15 * scale))
                        .foregroundColor(Term.accent)
                        .padding(.leading, 12)
                    TextField("écris un message…", text: $vm.input, axis: .vertical)
                        .focused($inputFocused)
                        .font(Term.mono(15 * scale))
                        .foregroundColor(Term.text)
                        .lineLimit(1...6)
                        .padding(.vertical, 10)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(minHeight: 42 * scale, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Term.background))
            .overlay(
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .stroke(dictation.isRecording ? Term.accent.opacity(0.65) : Term.border, lineWidth: 1)
            )

            // Micro : juste à gauche du bouton d'envoi.
            // Micro : démarre la dictée, puis devient un carré qui l'arrête sans envoyer.
            Button {
                toggleDictation()
            } label: {
                Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(dictation.isRecording ? Color.white : Term.text)
                    .frame(width: 38 * scale, height: 38 * scale)
                    .background(Circle().fill(dictation.isRecording ? Color.red : Term.panelElevated))
                    .overlay(Circle().stroke(dictation.isRecording ? Color.clear : Term.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictation.isRecording ? "Arrêter la dictée" : "Dicter le message")

            if vm.isWriting && !hasText && !dictation.isRecording {
                // Pendant une génération sans texte : bouton d'arrêt.
                Button { vm.stopGeneration() } label: {
                    ZStack {
                        Circle().fill(Term.panelElevated)
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13 * scale, weight: .bold))
                            .foregroundColor(Term.text)
                    }
                    .frame(width: 38 * scale, height: 38 * scale)
                    .overlay(Circle().stroke(Term.accent.opacity(0.6), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Arrêter la génération")
            } else if vm.isWriting && !dictation.isRecording {
                // Envoi possible pendant la génération : le message rejoint la file d'attente.
                Button(action: sendCurrent) {
                    ZStack {
                        Circle().fill(canSend ? Term.accent : Term.panelElevated)
                        Image(systemName: canSend ? "arrow.up" : "arrow.up")
                            .font(.system(size: 14 * scale, weight: .bold))
                            .foregroundColor(canSend ? Term.onAccent : Term.muted)
                    }
                    .frame(width: 38 * scale, height: 38 * scale)
                    .overlay(Circle().stroke(canSend ? Color.clear : Term.border, lineWidth: 1))
                }
                .disabled(!canSend)
                .accessibilityLabel("Envoyer (mise en file d'attente)")
            } else {
                Button(action: sendCurrent) {
                    ZStack {
                        Circle().fill(canSend ? Term.accent : Term.panelElevated)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15 * scale, weight: .bold))
                            .foregroundColor(canSend ? Term.onAccent : Term.muted)
                    }
                    .frame(width: 38 * scale, height: 38 * scale)
                    .overlay(Circle().stroke(canSend ? Color.clear : Term.border, lineWidth: 1))
                }
                .disabled(!canSend)
                .accessibilityLabel("Envoyer")
            }
        }
    }

    /// Petite barre au-dessus de la saisie : « Modification d'un message », crayon à droite.
    private func editHintBar(_ scale: CGFloat) -> some View {
        HStack(spacing: 8) {
            Button {
                Haptics.play(.navigation)
                editingMessageID = nil
                vm.input = ""
                inputFocused = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundColor(Term.muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Annuler la modification")

            Spacer(minLength: 0)
            Text("Modification d'un message")
                .font(Term.mono(11 * scale))
                .foregroundColor(Term.accent)
            Spacer(minLength: 0)

            Image(systemName: "pencil")
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundColor(Term.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Term.panelElevated))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Term.accent.opacity(0.45), lineWidth: 1))
    }

    private func editingBar(_ scale: CGFloat) -> some View {
        let hasText = !editText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            Image(systemName: "pencil")
                .font(.system(size: 14 * scale, weight: .semibold))
                .foregroundColor(Term.accent)
                .frame(width: 38 * scale, height: 38 * scale)
                .background(Circle().fill(Term.accentSoft))
            HStack(alignment: .center, spacing: 8) {
                Text("Modifier")
                    .font(Term.mono(11))
                    .foregroundColor(Term.accent)
                    .padding(.leading, 12)
                TextField("Modifier le message", text: $editText, axis: .vertical)
                    .focused($inputFocused)
                    .font(Term.mono(15 * scale))
                    .foregroundColor(Term.text)
                    .lineLimit(1...4)
                    .padding(.vertical, 10)
                    .padding(.trailing, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 42 * scale, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(Term.background))
            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Term.accent.opacity(0.65), lineWidth: 1))

            Button {
                Haptics.play(.navigation)
                editingMessageID = nil
                editText = ""
                vm.input = ""
                inputFocused = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13 * scale, weight: .bold))
                    .foregroundColor(Term.text)
                    .frame(width: 38 * scale, height: 38 * scale)
                    .background(Circle().fill(Term.panelElevated))
                    .overlay(Circle().stroke(Term.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Annuler la modification")

            Button {
                confirmEdit()
            } label: {
                ZStack {
                    Circle().fill(hasText && !vm.isWriting ? Term.accent : Term.panelElevated)
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15 * scale, weight: .bold))
                        .foregroundColor(hasText && !vm.isWriting ? Term.onAccent : Term.muted)
                }
                .frame(width: 38 * scale, height: 38 * scale)
                .overlay(Circle().stroke(hasText && !vm.isWriting ? Color.clear : Term.border, lineWidth: 1))
            }
            .disabled(!hasText || vm.isWriting)
            .accessibilityLabel("Enregistrer et renvoyer le message")
        }
    }

    private func toggleDictation() {
        Haptics.play(.navigation)
        if dictation.isRecording {
            dictation.stop()
        } else {
            dictationBase = vm.input
            inputFocused = false
            dismissKeyboard()
            dictation.toggle()
        }
    }

    /// Texte de la saisie avant la dictée, suivi de ce qui vient d'être dicté.
    private func composedDictation(_ spoken: String) -> String {
        if spoken.isEmpty { return dictationBase }
        if dictationBase.isEmpty { return spoken }
        return dictationBase.hasSuffix(" ") ? dictationBase + spoken : dictationBase + " " + spoken
    }

    private func sendCurrent() {
        if dictation.isRecording {
            dictation.stop()
            vm.input = composedDictation(dictation.transcript)
        }
        if editingMessageID != nil { confirmEdit(); return }
        let text = vm.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        inputFocused = false
        Haptics.play(.navigation)
        vm.send()
        dictationBase = ""
        dictation.resetTranscript()
    }

    private func confirmEdit() {
        guard let id = editingMessageID else { return }
        let text = vm.input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        editingMessageID = nil
        editText = ""
        vm.input = ""
        inputFocused = false
        Haptics.play(.navigation)
        Task { await vm.editAndResend(messageID: id, text: text) }
    }
}

/// Un message : l'utilisateur à droite dans une bulle, Syntax à gauche sans bulle.
/// Les options sont affichées sous chaque message (et aussi au menu « … » pour l'IA).
struct MessageView: View {
    let message: Message
    let aiFont: AIFont
    let scale: CGFloat
    let showCursor: Bool
    let speaking: Bool
    let busy: Bool
    let isEditing: Bool
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onRetry: () -> Void
    let onSpeak: () -> Void
    let onToggleReasoning: () -> Void

    var body: some View {
        if message.role == "user" {
            userMessage
        } else {
            assistantMessage
        }
    }

    // MARK: Messages utilisateur

    private var userMessage: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                Text(message.text)
                    .font(Term.mono(15 * scale))
                    .foregroundColor(Term.text)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(Term.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(message.queued ? Term.accent.opacity(0.7) : Term.accent.opacity(0.35),
                                    style: StrokeStyle(lineWidth: 1, dash: message.queued ? [4, 3] : []))
                    )

                if message.queued {
                    HStack(spacing: 5) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .semibold))
                        Text("En attente d'envoi")
                            .font(Term.mono(11))
                    }
                    .foregroundColor(Term.accent)
                    .padding(.trailing, 2)
                }

                if !isEditing {
                    HStack(spacing: 5) {
                        actionChip("Copier", icon: "doc.on.doc", action: onCopy)
                        actionChip("Modifier", icon: "pencil", action: onEdit, disabled: busy)
                    }
                    .opacity(busy ? 0.55 : 1)
                    .padding(.trailing, 2)
                }
            }
        }
        .contextMenu {
            Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
            Button { onEdit() } label: { Label("Modifier", systemImage: "pencil") }
                .disabled(busy)
        }
    }

    // MARK: Réponses de Syntax

    private var assistantMessage: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                Text("Syntax")
                    .font(Term.mono(11))
                    .fontWeight(.semibold)
            }
            .foregroundColor(Term.accent)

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

            if message.text.isEmpty && showCursor {
                TerminalSpinner(label: message.reasoning.isEmpty ? "syntax réfléchit" : "syntax écrit", showCursor: false)
            } else if !message.text.isEmpty || message.reasoning.isEmpty {
                Text(answerText)
                    .font(aiFont.font(size: 17 * scale))
                    .foregroundColor(Term.text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !message.text.isEmpty {
                assistantActions
                    .opacity(busy ? 0.55 : 1)
            }
        }
        .contextMenu {
            Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
            Button { onRetry() } label: { Label("Réessayer", systemImage: "arrow.clockwise") }
                .disabled(busy)
            Button { onSpeak() } label: { Label("Lecture à voix haute", systemImage: "speaker.wave.2.fill") }
        }
    }

    private var answerText: String {
        if message.text.isEmpty {
            return showCursor ? "…" : ""
        }
        return message.text + (showCursor ? " ▌" : "")
    }

    private var assistantActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                actionChip("Copier", icon: "doc.on.doc", action: onCopy, disabled: busy)
                actionChip("Réessayer", icon: "arrow.clockwise", action: onRetry, disabled: busy)
                actionChip("Lecture à voix haute",
                           icon: speaking ? "stop.fill" : "speaker.wave.2.fill",
                           action: onSpeak,
                           active: speaking,
                           disabled: busy)

                // « ... » : mêmes options que sous la réponse, avec icônes.
                Menu {
                    Button { onCopy() } label: { Label("Copier", systemImage: "doc.on.doc") }
                    Button { onRetry() } label: { Label("Réessayer", systemImage: "arrow.clockwise") }
                        .disabled(busy)
                    Button { onSpeak() } label: { Label("Lecture à voix haute", systemImage: "speaker.wave.2.fill") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Term.muted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Term.panel.opacity(0.85)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Term.border.opacity(0.8), lineWidth: 1)
                        )
                }
                .disabled(busy)
                .accessibilityLabel("Plus d'options")
            }
            .padding(.vertical, 1)
        }
    }

    private func actionChip(_ title: String, icon: String, action: @escaping () -> Void,
                            active: Bool = false, disabled: Bool = false) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(ActionChipButtonStyle(active: active))
        .accessibilityLabel(title)
        .disabled(disabled)
    }
}

/// Ligne « Réflexion » : en cours, puis terminée. Un tap la déroule pour lire le texte.
/// La réflexion n'est jamais affichée dans le corps de la réponse.
struct ReasoningLine: View {
    let done: Bool
    let expanded: Bool
    let text: String
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onTap) {
                HStack(spacing: 6) {
                    if done {
                        Text("✓").foregroundColor(Term.ok)
                        Text("réflexion").foregroundColor(Term.muted)
                    } else {
                        TerminalSpinner(label: "réflexion", showCursor: false)
                    }
                    Text(expanded ? "▾" : "▸").foregroundColor(Term.muted)
                    Spacer(minLength: 0)
                }
                .font(Term.mono(12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Afficher la réflexion" : "Réflexion en cours")

            if expanded {
                Text(text)
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .textSelection(.enabled)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(Rectangle().fill(Term.accent.opacity(0.5)).frame(width: 1), alignment: .leading)
            }
        }
    }
}

/// Animation terminal : un spinner en braille et un curseur qui clignote.
struct TerminalSpinner: View {
    let label: String
    var showCursor: Bool = true
    private let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let frame = frames[Int(t * 12) % frames.count]
            let cursorOn = Int(t * 2) % 2 == 0
            HStack(spacing: 6) {
                Text(frame).foregroundColor(Term.accent)
                if !label.isEmpty {
                    Text(label).foregroundColor(Term.muted)
                }
                if showCursor {
                    Rectangle()
                        .fill(Term.accent)
                        .frame(width: 7, height: 13)
                        .opacity(cursorOn ? 1 : 0)
                }
            }
            .font(Term.mono(12))
        }
    }
}

enum Starters {
    static let all: [String] = [
        "Explique-moi un concept simplement",
        "Aide-moi à écrire un message",
        "Propose-moi 5 idées de projet",
        "Fais-moi un plan pour apprendre Swift",
        "Quelle heure est-il à Paris ?",
        "Quel temps fait-il à Paris ?",
        "Combien font 12,5 × 4 + 3 ?",
        "Convertis 10 miles en kilomètres",
    ]
}


/// Ferme le clavier, où que l'on tape hors de la zone de saisie.
func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
