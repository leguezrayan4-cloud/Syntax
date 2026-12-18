import SwiftUI

/// Mémoire : notes que l'utilisateur a demandé à Syntax de retenir (stockées dans son dossier).
struct MemoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [MemoryNote] = []
    @State private var newText = ""
    @State private var error: String?
    @State private var pendingDelete: MemoryNote?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("$ mémoire", systemImage: "brain.head.profile")
                        .font(Term.mono(18))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") {
                        Haptics.play(.navigation)
                        dismiss()
                    }
                    .font(Term.mono(14))
                    .foregroundColor(Term.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Term.accentSoft)
                    .clipShape(Capsule())
                }
                Text("Syntax retient une information seulement quand tu le lui demandes. Tu peux aussi en ajouter ou en supprimer ici.")
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    TextField("ajouter une note…", text: $newText)
                        .font(Term.mono(14))
                        .foregroundColor(Term.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Term.border, lineWidth: 1))
                    Button {
                        Haptics.play(.navigation)
                        Task { await add() }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Term.onAccent)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Term.accent))
                    }
                    .disabled(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                    .accessibilityLabel("Ajouter la note")
                }

                if let error {
                    errorBanner(error)
                }

                if notes.isEmpty {
                    Spacer(minLength: 10)
                    VStack(spacing: 8) {
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 28))
                            .foregroundColor(Term.muted)
                        Text("Aucune note pour l'instant")
                            .font(Term.mono(14))
                            .foregroundColor(Term.text)
                        Text("Demande par exemple à Syntax : « Retiens que je préfère les réponses courtes ».")
                            .font(Term.mono(11))
                            .foregroundColor(Term.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(notes) { note in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "note.text")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(Term.accent)
                                        .padding(.top, 2)
                                    Text(note.text)
                                        .font(Term.mono(13))
                                        .foregroundColor(Term.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                    Button {
                                        Haptics.play(.warning)
                                        pendingDelete = note
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(Term.danger)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(Term.danger.opacity(0.1)))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Supprimer la note")
                                }
                                .padding(12)
                                .background(Term.panel)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Term.border, lineWidth: 1))
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
            .padding(16)
        }
        .task { await load() }
        .confirmationDialog("Supprimer cette note ?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let note = pendingDelete {
                    pendingDelete = nil
                    Task { await remove(note) }
                }
            }
            Button("Annuler", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Elle ne sera plus utilisée par Syntax.")
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
            Text(message)
                .font(Term.mono(12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundColor(.orange)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.1)))
    }

    private func load() async {
        do {
            notes = try await API.send(NotesReply.self, "GET", "api/memory").notes
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add() async {
        let text = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            notes = try await API.send(NotesReply.self, "POST", "api/memory", body: ["text": text]).notes
            newText = ""
            error = nil
            ToastCenter.shared.show(.success, "Note ajoutée")
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }

    private func remove(_ note: MemoryNote) async {
        do {
            notes = try await API.send(NotesReply.self, "DELETE", "api/memory/" + note.id).notes
            error = nil
            ToastCenter.shared.show(.success, "Note supprimée")
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }
}

/// Corbeille : conversations supprimées, récupérables pendant 30 jours.
struct TrashView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ServerConversation] = []
    @State private var error: String?
    @State private var pendingPurge: ServerConversation?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("$ corbeille", systemImage: "trash")
                        .font(Term.mono(18))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") {
                        Haptics.play(.navigation)
                        dismiss()
                    }
                    .font(Term.mono(14))
                    .foregroundColor(Term.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Term.accentSoft)
                    .clipShape(Capsule())
                }
                Text("Les conversations supprimées sont gardées 30 jours. Tu peux les restaurer ou les effacer définitivement.")
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if let error {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(error)
                            .font(Term.mono(12))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(.orange)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.1)))
                }

                if items.isEmpty {
                    Spacer(minLength: 10)
                    VStack(spacing: 8) {
                        Image(systemName: "trash")
                            .font(.system(size: 28))
                            .foregroundColor(Term.muted)
                        Text("La corbeille est vide")
                            .font(Term.mono(14))
                            .foregroundColor(Term.text)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(items) { c in
                                HStack(spacing: 10) {
                                    ZStack {
                                        Circle().fill(Term.panelElevated).frame(width: 32, height: 32)
                                        Image(systemName: "bubble.left")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(Term.muted)
                                    }
                                    Text(c.title)
                                        .font(Term.mono(13))
                                        .foregroundColor(Term.text)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button {
                                        Haptics.play(.success)
                                        Task { await restore(c) }
                                    } label: {
                                        Label("Restaurer", systemImage: "arrow.uturn.backward")
                                            .font(Term.mono(11))
                                            .foregroundColor(Term.ok)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .background(Capsule().fill(Term.ok.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                    Button {
                                        Haptics.play(.warning)
                                        pendingPurge = c
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(Term.danger)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(Term.danger.opacity(0.1)))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Effacer définitivement")
                                }
                                .padding(11)
                                .background(Term.panel)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Term.border, lineWidth: 1))
                            }
                        }
                        .padding(.bottom, 12)
                    }
                }
            }
            .padding(16)
        }
        .task { await load() }
        .confirmationDialog("Effacer définitivement cette conversation ?", isPresented: Binding(
            get: { pendingPurge != nil },
            set: { if !$0 { pendingPurge = nil } }
        ), titleVisibility: .visible) {
            Button("Effacer définitivement", role: .destructive) {
                if let c = pendingPurge {
                    pendingPurge = nil
                    Task { await purge(c) }
                }
            }
            Button("Annuler", role: .cancel) { pendingPurge = nil }
        } message: {
            Text("Cette action est définitive : la conversation ne pourra pas être restaurée.")
        }
    }

    private func load() async {
        do {
            items = try await API.send(ConversationList.self, "GET", "api/trash").conversations
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func restore(_ c: ServerConversation) async {
        do {
            _ = try await API.send(OKReply.self, "POST", "api/trash/\(c.id)/restore")
            await load()
            await vm.loadList(silent: true)
            ToastCenter.shared.show(.success, "Conversation restaurée")
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }

    private func purge(_ c: ServerConversation) async {
        do {
            _ = try await API.send(OKReply.self, "DELETE", "api/trash/\(c.id)")
            await load()
            ToastCenter.shared.show(.success, "Conversation supprimée définitivement")
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }
}
