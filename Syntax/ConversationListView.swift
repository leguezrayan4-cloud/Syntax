import SwiftUI

struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    @Binding var tabBarHidden: Bool
    @State private var path: [String] = []
    @State private var renameID: String?
    @State private var newTitle = ""
    @State private var deleteID: String?
    @State private var searchText = ""
    @State private var isEditing = false
    @State private var selection: Set<String> = []
    @State private var showDeleteSelected = false

    private var filtered: [Conversation] {
        let visible = store.visible
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return visible }
        return visible.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List(selection: isEditing ? $selection : .constant([])) {
                if filtered.isEmpty {
                    Text(t("list.empty"))
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered) { conversation in
                    row(conversation)
                }
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: t("list.search"))
            .environment(\.editMode, .constant(isEditing ? .active : .inactive))
            .safeAreaInset(edge: .bottom) {
                if !isEditing {
                    newConversationButton
                } else if !selection.isEmpty {
                    deleteSelectedButton
                }
            }
            .navigationTitle(t("list.title"))
            .navigationDestination(for: String.self) { id in
                ChatView(conversationID: id, store: store, tabBarHidden: $tabBarHidden)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(isEditing ? t("list.done") : t("list.edit")) {
                        withAnimation {
                            isEditing.toggle()
                            if !isEditing { selection.removeAll() }
                        }
                        Haptics.play(.navigation)
                    }
                }
            }
            .alert(t("common.rename"), isPresented: Binding(
                get: { renameID != nil },
                set: { if !$0 { renameID = nil } }
            )) {
                TextField(t("common.rename"), text: $newTitle)
                Button(t("common.save")) {
                    if let id = renameID {
                        store.rename(id, to: newTitle)
                        ToastCenter.shared.show(.success, t("toast.renamed"))
                        Haptics.play(.success)
                    }
                    renameID = nil
                }
                Button(t("common.cancel"), role: .cancel) { renameID = nil }
            }
            .confirmationDialog(t("common.delete"), isPresented: Binding(
                get: { deleteID != nil },
                set: { if !$0 { deleteID = nil } }
            ), titleVisibility: .visible) {
                Button(t("common.delete"), role: .destructive) {
                    if let id = deleteID {
                        withAnimation { store.delete(id) }
                        ToastCenter.shared.show(.info, t("toast.deleted"))
                        Haptics.play(.warning)
                    }
                    deleteID = nil
                }
                Button(t("common.cancel"), role: .cancel) { deleteID = nil }
            }
            .confirmationDialog(t("list.delete.selected"), isPresented: $showDeleteSelected, titleVisibility: .visible) {
                Button(t("common.delete"), role: .destructive) {
                    withAnimation { store.delete(selection) }
                    ToastCenter.shared.show(.info, t("toast.deleted.plural"))
                    Haptics.play(.warning)
                    selection.removeAll()
                    isEditing = false
                }
                Button(t("common.cancel"), role: .cancel) {}
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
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
        .disabled(isEditing)
        .tag(conversation.id)
        .contextMenu {
            Button {
                newTitle = conversation.title
                renameID = conversation.id
            } label: {
                Label(t("common.rename"), systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteID = conversation.id
            } label: {
                Label(t("common.delete"), systemImage: "trash")
            }
        }
        .swipeActions {
            // withAnimation explicite autour de la mutation du tableau publié
            // pour éviter le clignotement (la ligne disparaissait puis
            // réapparaissait avant que `visible` ne se recalcule proprement).
            Button(role: .destructive) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    store.delete(conversation.id)
                }
                ToastCenter.shared.show(.info, t("toast.deleted"))
                Haptics.play(.warning)
            } label: {
                Label(t("common.delete"), systemImage: "trash")
            }
        }
    }

    private var newConversationButton: some View {
        Button {
            withAnimation { path.append(store.create()) }
            Haptics.play(.navigation)
        } label: {
            Label(t("list.new"), systemImage: "plus")
        }
        .buttonStyle(GradientCapsuleButtonStyle())
        .padding(.horizontal)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
    }

    private var deleteSelectedButton: some View {
        Button(role: .destructive) {
            showDeleteSelected = true
        } label: {
            Label("\(t("list.delete.selected")) (\(selection.count))", systemImage: "trash")
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .padding(.horizontal)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
    }
}
