import SwiftUI

struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    @State private var path: [UUID] = []
    @State private var showSettings = false
    @State private var renameID: UUID?
    @State private var newTitle = ""
    @State private var deleteID: UUID?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.conversations.isEmpty {
                    Text("Aucune conversation. Appuie sur le crayon pour commencer.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.conversations) { conversation in
                    NavigationLink(value: conversation.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(conversation.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text(conversation.updatedAt, style: .relative)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    .contextMenu {
                        Button {
                            newTitle = conversation.title
                            renameID = conversation.id
                        } label: {
                            Label("Renommer", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            deleteID = conversation.id
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            deleteID = conversation.id
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Syntax")
            .navigationDestination(for: UUID.self) { id in
                ChatView(conversationID: id, store: store)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        path.append(store.create())
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .alert("Renommer", isPresented: Binding(
                get: { renameID != nil },
                set: { if !$0 { renameID = nil } }
            )) {
                TextField("Titre", text: $newTitle)
                Button("Enregistrer") {
                    if let id = renameID {
                        store.rename(id, to: newTitle)
                    }
                    renameID = nil
                }
                Button("Annuler", role: .cancel) {
                    renameID = nil
                }
            }
            .confirmationDialog(
                "Supprimer cette conversation ?",
                isPresented: Binding(
                    get: { deleteID != nil },
                    set: { if !$0 { deleteID = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Supprimer", role: .destructive) {
                    if let id = deleteID {
                        store.delete(id)
                    }
                    deleteID = nil
                }
                Button("Annuler", role: .cancel) {
                    deleteID = nil
                }
            } message: {
                Text("Cette action est définitive.")
            }
        }
    }
}
