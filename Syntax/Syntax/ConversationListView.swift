import SwiftUI

struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    @State private var path: [UUID] = []
    @State private var searchText = ""
    @State private var editing = false
    @State private var selected = Set<UUID>()
    @State private var renameID: UUID?
    @State private var newTitle = ""
    @State private var deleteIDs = Set<UUID>()
    @State private var showDelete = false

    private var filtered: [Conversation] {
        guard !searchText.isEmpty else { return store.conversations }
        return store.conversations.filter { $0.title.localizedCaseInsensitiveContains(searchText) || $0.messages.contains { $0.text.localizedCaseInsensitiveContains(searchText) } }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                AppBackground()
                VStack(spacing: 0) {
                    if !store.conversations.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Rechercher une conversation", text: $searchText)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            if !searchText.isEmpty { Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
                        }.padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal).padding(.top, 8)
                    }
                    List {
                        if filtered.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 30)).foregroundStyle(.secondary)
                                Text(searchText.isEmpty ? "Aucune conversation" : "Aucun résultat").font(.headline)
                                Text(searchText.isEmpty ? "Crée ta première conversation avec le bouton Nouveau." : "Essaie un autre terme de recherche.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity).padding(.vertical, 30).listRowBackground(Color.clear)
                        }
                        ForEach(filtered) { conversation in
                            HStack(spacing: 12) {
                                if editing {
                                    Image(systemName: selected.contains(conversation.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selected.contains(conversation.id) ? .orange : .secondary)
                                }
                                Button {
                                    if editing { toggleSelection(conversation.id) } else { path.append(conversation.id) }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(conversation.title).font(.headline).lineLimit(1).foregroundStyle(.primary)
                                            Text(conversation.messages.last?.text ?? "Aucun message")
                                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            Text(conversation.updatedAt, style: .relative).font(.caption2).foregroundStyle(.tertiary)
                                        }
                                        Spacer(minLength: 4)
                                        if !editing { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                            .padding(.vertical, 5)
                            .listRowBackground(Theme.card)
                            .contextMenu {
                                Button { newTitle = conversation.title; renameID = conversation.id } label: { Label("Renommer", systemImage: "pencil") }
                                Button { store.duplicate(conversation.id); Toaster.shared.show("Conversation dupliquée") } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                                Button(role: .destructive) { deleteIDs = [conversation.id]; showDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                            }
                            .swipeActions {
                                Button { newTitle = conversation.title; renameID = conversation.id } label: { Label("Renommer", systemImage: "pencil") }.tint(.orange)
                                Button(role: .destructive) { deleteIDs = [conversation.id]; showDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .refreshable { await store.refresh(); Toaster.shared.show("Liste rechargée", kind: .info) }
                    .padding(.bottom, 74)
                }
                HStack(spacing: 12) {
                    if editing {
                        Button { if selected.count == store.conversations.count { selected.removeAll() } else { selected = Set(store.conversations.map(\.id)) } } label: {
                            Text(selected.count == store.conversations.count ? "Tout désélectionner" : "Tout sélectionner").frame(maxWidth: .infinity).padding(.vertical, 15).background(Theme.card, in: Capsule())
                        }
                        Button { deleteIDs = selected; showDelete = true } label: {
                            Label("Supprimer (\(selected.count))", systemImage: "trash").frame(maxWidth: .infinity).padding(.vertical, 15).background(Theme.gradient, in: Capsule()).foregroundStyle(.black)
                        }.disabled(selected.isEmpty).opacity(selected.isEmpty ? 0.45 : 1)
                    } else {
                        Button { path.append(store.create()); Haptics.play() } label: {
                            Label("Nouveau", systemImage: "plus").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 16).background(Theme.gradient, in: Capsule()).foregroundStyle(.black)
                        }
                    }
                }.padding(.horizontal).padding(.bottom, 8).background(LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom))
            }
            .navigationTitle("Syntax")
            .navigationDestination(for: UUID.self) { id in ChatView(conversationID: id, store: store) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(editing ? "Terminé" : "Modifier") { editing.toggle(); selected.removeAll(); Haptics.play() }.tint(.orange)
                }
            }
            .alert("Renommer la conversation", isPresented: Binding(get: { renameID != nil }, set: { if !$0 { renameID = nil } })) {
                TextField("Titre", text: $newTitle)
                Button("Enregistrer") { if let id = renameID { store.rename(id, to: newTitle); Toaster.shared.show("Conversation renommée") }; renameID = nil }
                Button("Annuler", role: .cancel) { renameID = nil }
            }
            .confirmationDialog(deleteIDs.count > 1 ? "Supprimer les conversations sélectionnées ?" : "Supprimer cette conversation ?", isPresented: $showDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { store.delete(deleteIDs); selected.subtract(deleteIDs); deleteIDs.removeAll(); Toaster.shared.show("Conversation(s) supprimée(s)") }
                Button("Annuler", role: .cancel) { deleteIDs.removeAll() }
            }
        }.tint(.orange)
    }

    private func toggleSelection(_ id: UUID) { if selected.contains(id) { selected.remove(id) } else { selected.insert(id) } }
}
