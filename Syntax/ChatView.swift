import SwiftUI

/// Écran principal : en-tête, messages, file d'attente, lecture vocale, saisie et dictée.
struct MainView: View {
    @ObservedObject var app: AppModel
    @StateObject private var vm = ChatViewModel()
    @StateObject private var speech = SpeechOutput()
    @StateObject private var dictation = Dictation()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue

    @State private var showDrawer = false
    @State private var showSettings = false
    @State private var showMemory = false
    @State private var showTrash = false

    private var aiFont: AIFont { AIFont(rawValue: aiFontRaw) ?? .nunito }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(spacing: 0) {
                header
                messagesList
                if !vm.queue.isEmpty { queueBar }
                if speech.speakingID != nil { speakBar }
                if let err = vm.errorText {
                    Text("! " + err)
                        .font(Term.mono(12))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                }
                inputBar
            }

            if showDrawer {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { showDrawer = false }
                SidebarView(
                    vm: vm,
                    onClose: { showDrawer = false },
                    onMemory: { showMemory = true },
                    onTrash: { showTrash = true }
                )
                .frame(width: 300)
                .transition(.move(edge: .leading))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showDrawer)
        .task { await vm.loadList() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await vm.drain() } }
        }
        .sheet(isPresented: $showSettings) { SettingsView(app: app) }
        .sheet(isPresented: $showMemory) { MemoryView() }
        .sheet(isPresented: $showTrash) { TrashView(vm: vm) }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 14) {
            Button { showDrawer.toggle() } label: {
                Image(systemName: "line.3.horizontal").foregroundColor(Term.text)
            }
            Circle().fill(Term.ok).frame(width: 8, height: 8)
            Text("syntax ~ ia")
                .font(Term.mono(15))
                .foregroundColor(Term.text)
            Spacer()
            if !vm.messages.isEmpty {
                ShareLink(item: vm.exportText()) {
                    Image(systemName: "square.and.arrow.up").foregroundColor(Term.muted)
                }
            }
            Button { vm.newChat() } label: {
                Image(systemName: "square.and.pencil").foregroundColor(Term.muted)
            }
            .disabled(vm.isWriting)
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").foregroundColor(Term.muted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Term.panel.ignoresSafeArea(.container, edges: .top))
        .overlay(Rectangle().fill(Term.border).frame(height: 1), alignment: .bottom)
    }

    // MARK: Messages

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(vm.messages) { msg in
                        MessageView(
                            message: msg,
                            aiFont: aiFont,
                            showCursor: vm.isWriting && msg.id == vm.messages.last?.id,
                            speaking: speech.speakingID == msg.id,
                            onToggleReasoning: { toggleReasoning(msg.id) },
                            onSpeak: {
                                if speech.speakingID == msg.id { speech.stop() }
                                else { speech.speak(msg.text, id: msg.id) }
                            }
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
                if let id = vm.messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }

    private func toggleReasoning(_ id: UUID) {
        guard let i = vm.messages.firstIndex(where: { $0.id == id }) else { return }
        vm.messages[i].reasoningExpanded.toggle()
    }

    // MARK: File d'attente

    private var queueBar: some View {
        HStack(spacing: 10) {
            Text("⏳ \(vm.queue.count) message\(vm.queue.count > 1 ? "s" : "") en attente")
                .font(Term.mono(12))
                .foregroundColor(Term.accent)
            Spacer()
            Button("Réessayer") { Task { await vm.drain() } }
                .font(Term.mono(12)).foregroundColor(Term.text)
            Button("Effacer") { vm.clearQueue() }
                .font(Term.mono(12)).foregroundColor(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.panel)
    }

    // MARK: Lecture vocale

    private var speakBar: some View {
        HStack(spacing: 18) {
            Text(speech.paused ? "Lecture en pause" : "Lecture…")
                .font(Term.mono(12)).foregroundColor(Term.muted)
            Spacer()
            Button { speech.togglePause() } label: {
                Image(systemName: speech.paused ? "play.fill" : "pause.fill").foregroundColor(Term.accent)
            }
            Button { speech.stop() } label: {
                Image(systemName: "stop.fill").foregroundColor(Term.text)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Term.panel)
    }

    // MARK: Saisie

    private var inputBar: some View {
        let empty = vm.input.trimmingCharacters(in: .whitespaces).isEmpty
        return HStack(alignment: .center, spacing: 10) {
            Text("$")
                .font(Term.mono(16))
                .foregroundColor(Term.accent)
            TextField(dictation.isRecording ? "j'écoute…" : "écris un message…", text: $vm.input, axis: .vertical)
                .font(Term.mono(15))
                .foregroundColor(Term.text)
                .lineLimit(1...5)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                dictation.toggle { text in vm.input = text }
            } label: {
                Image(systemName: dictation.isRecording ? "stop.circle.fill" : "mic.fill")
                    .foregroundColor(dictation.isRecording ? .red : Term.muted)
                    .font(.system(size: 18))
            }
            Button { vm.send() } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Term.background)
                    .frame(width: 30, height: 30)
                    .background(Term.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(empty)
            .opacity(empty ? 0.4 : 1)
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
    let speaking: Bool
    let onToggleReasoning: () -> Void
    let onSpeak: () -> Void

    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.text)
                        .font(Term.mono(15))
                        .foregroundColor(Term.text)
                        .textSelection(.enabled)
                        .padding(12)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Term.accent.opacity(0.5), lineWidth: 1))
                    if message.queued {
                        Text("en attente")
                            .font(Term.mono(11)).foregroundColor(Term.accent)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("syntax ›").font(Term.mono(12)).foregroundColor(Term.ok)
                    Spacer()
                    if !message.text.isEmpty {
                        Button(action: onSpeak) {
                            Image(systemName: speaking ? "stop.fill" : "speaker.wave.2")
                                .font(.system(size: 12))
                                .foregroundColor(Term.muted)
                        }
                    }
                }

                ForEach(Array(message.activities.enumerated()), id: \.offset) { _, act in
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Term.ok)
                        Text(act).font(Term.mono(12)).foregroundColor(Term.muted)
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
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Term.ok)
                } else {
                    ProgressView().scaleEffect(0.7).tint(Term.accent)
                }
                Text(done ? "Réflexion" : "Réflexion…")
                    .font(Term.mono(13)).foregroundColor(Term.text)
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
                    .font(Term.mono(12)).foregroundColor(Term.muted)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Term.panel.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(Rectangle().fill(Term.accent.opacity(0.6)).frame(width: 2), alignment: .leading)
            }
        }
    }
}

/// Ferme le clavier, où que l'on tape hors de la zone de saisie.
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
