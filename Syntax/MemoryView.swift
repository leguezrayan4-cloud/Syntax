import SwiftUI

/// Mémoire : notes que l'utilisateur a demandé à Syntax de retenir (stockées dans son dossier).
struct MemoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [MemoryNote] = []
    @State private var newText = ""
    @State private var error: String?

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("$ memoire").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") { dismiss() }.font(Term.mono(16)).foregroundColor(Term.accent)
                }
                Text("Syntax retient une information seulement quand tu le lui demandes. Tu peux aussi en ajouter ici.")
                    .font(Term.mono(12)).foregroundColor(Term.muted)

                HStack {
                    TextField("ajouter une note…", text: $newText)
                        .font(Term.mono(14)).foregroundColor(Term.text)
                        .padding(10)
                        .background(Term.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Button("+") { Task { await add() } }
                        .font(Term.mono(18)).foregroundColor(Term.background)
                        .frame(width: 40, height: 40)
                        .background(Term.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if let error { Text("! " + error).font(Term.mono(12)).foregroundColor(.red) }

                List {
                    ForEach(notes) { note in
                        Text(note.text)
                            .font(Term.mono(13)).foregroundColor(Term.text)
                            .listRowBackground(Term.panel)
                            .swipeActions {
                                Button(role: .destructive) { Task { await remove(note) } } label: {
                                    Label("Supprimer", systemImage: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .padding(16)
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
        do { notes = try await API.send(NotesReply.self, "GET", "api/memory").notes }
        catch { self.error = error.localizedDescription }
    }

    private func add() async {
        let text = newText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        do {
            notes = try await API.send(NotesReply.self, "POST", "api/memory", body: ["text": text]).notes
            newText = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func remove(_ note: MemoryNote) async {
        do { notes = try await API.send(NotesReply.self, "DELETE", "api/memory/" + note.id).notes }
        catch { self.error = error.localizedDescription }
    }
}

/// Corbeille : conversations supprimées, récupérables pendant 30 jours.
struct TrashView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ServerConversation] = []

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("$ corbeille").font(Term.mono(18)).foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") { dismiss() }.font(Term.mono(16)).foregroundColor(Term.accent)
                }
                Text("Les conversations supprimées sont gardées 30 jours.")
                    .font(Term.mono(12)).foregroundColor(Term.muted)
                List {
                    ForEach(items) { c in
                        Text(c.title)
                            .font(Term.mono(14)).foregroundColor(Term.text)
                            .listRowBackground(Term.panel)
                            .swipeActions(edge: .leading) {
                                Button { Task { await restore(c) } } label: {
                                    Label("Restaurer", systemImage: "arrow.uturn.backward")
                                }.tint(Term.ok)
                            }
                            .swipeActions {
                                Button(role: .destructive) { Task { await purge(c) } } label: {
                                    Label("Effacer", systemImage: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .padding(16)
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func load() async {
        items = (try? await API.send(ConversationList.self, "GET", "api/trash"))?.conversations ?? []
    }

    private func restore(_ c: ServerConversation) async {
        _ = try? await API.send(OKReply.self, "POST", "api/trash/\(c.id)/restore")
        await load()
        await vm.loadList()
    }

    private func purge(_ c: ServerConversation) async {
        _ = try? await API.send(OKReply.self, "DELETE", "api/trash/\(c.id)")
        await load()
    }
}
