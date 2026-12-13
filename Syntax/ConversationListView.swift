import Combine
import SwiftUI
import UIKit

/// Destination d'une conversation. `prompt` permet de lancer une suggestion
/// de départ directement dans la nouvelle conversation.
struct ChatRoute: Hashable {
    let id: String
    var prompt: String? = nil
}

struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    @Binding var tabBarHidden: Bool
    @State private var path: [ChatRoute] = []
    @State private var renameID: String?
    @State private var newTitle = ""
    @State private var deleteID: String?
    @State private var searchText = ""
    @State private var isEditing = false
    @State private var selection: Set<String> = []
    @State private var showDeleteSelected = false

    private let suggestions = [
        "Explique-moi les bases de l'astronomie",
        "Aide-moi à organiser ma semaine",
        "Écris un email professionnel",
        "Donne-moi une idée de recette rapide",
        "Résume un texte que je vais coller",
        "Corrige mon orthographe"
    ]

    private var filtered: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = store.visible
        guard !query.isEmpty else { return visible }
        return visible.filter { conversation in
            if conversation.title.localizedCaseInsensitiveContains(query) { return true }
            return conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    private struct Section2: Identifiable {
        let id: String
        let title: String
        let items: [Conversation]
    }

    private var sections: [Section2] {
        let pinned = filtered.filter { $0.pinned }
        var buckets: [String: [Conversation]] = [:]
        for conversation in filtered where !conversation.pinned {
            buckets[Self.groupTitle(for: conversation.updatedAt), default: []].append(conversation)
        }
        let order = ["Aujourd'hui", "Hier", "7 derniers jours", "30 derniers jours", "Plus ancien"]
        var result: [Section2] = []
        if !pinned.isEmpty {
            result.append(Section2(id: "pinned", title: "Épinglées", items: pinned))
        }
        for title in order {
            if let items = buckets[title], !items.isEmpty {
                result.append(Section2(id: title, title: title, items: items))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if filtered.isEmpty {
                    ScrollView { emptyState }
                } else {
                    List(selection: isEditing ? $selection : .constant(Set<String>())) {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.items) { conversation in
                                    row(conversation)
                                }
                            } header: {
                                Text(section.title)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .textCase(nil)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .environment(\.editMode, .constant(isEditing ? .active : .inactive))
                }
            }
            .searchable(text: $searchText, prompt: t("list.search"))
            .safeAreaInset(edge: .bottom) {
                if !isEditing {
                    newConversationButton
                } else if !selection.isEmpty {
                    deleteSelectedButton
                }
            }
            .navigationTitle(t("list.title"))
            .navigationDestination(for: ChatRoute.self) { route in
                ChatView(
                    conversationID: route.id,
                    initialPrompt: route.prompt,
                    store: store,
                    tabBarHidden: $tabBarHidden
                )
            }
            .onReceive(NotificationCenter.default.publisher(for: .syntaxNewConversation)) { _ in
                openNewConversation()
            }
            .onAppear {
                if UserDefaults.standard.bool(forKey: "pendingNewConversation") {
                    UserDefaults.standard.set(false, forKey: "pendingNewConversation")
                    openNewConversation()
                }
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

    private var emptyState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 40)
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 86, height: 86)
                Image(systemName: searchText.isEmpty ? "bubble.left.and.bubble.right.fill" : "magnifyingglass")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.gradient)
            }
            VStack(spacing: 6) {
                Text(searchText.isEmpty ? "Commence une conversation" : "Aucun résultat")
                    .font(.title3.weight(.semibold))
                Text(searchText.isEmpty
                     ? "Choisis une suggestion ou écris ton propre message."
                     : "Aucune conversation ne contient « \(searchText) ».")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if searchText.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            start(suggestion)
                        } label: {
                            Text(suggestion)
                                .font(.footnote)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.1), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 20)
        .listRowSeparator(.hidden)
    }

    private func start(_ suggestion: String) {
        let id = store.create(title: String(suggestion.prefix(40)))
        path.append(ChatRoute(id: id, prompt: suggestion))
        Haptics.play(.navigation)
    }

    private func openNewConversation() {
        guard !isEditing else { return }
        withAnimation { path = [ChatRoute(id: store.create())] }
        Haptics.play(.navigation)
    }

    private func row(_ conversation: Conversation) -> some View {
        NavigationLink(value: ChatRoute(id: conversation.id)) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if conversation.pinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Text(conversation.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    if let preview = previewText(conversation) {
                        Text(preview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(conversation.updatedAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .padding(.vertical, 2)
        }
        .tag(conversation.id)
        .contextMenu {
            Button {
                store.togglePin(conversation.id)
            } label: {
                Label(conversation.pinned ? "Désépingler" : "Épingler", systemImage: conversation.pinned ? "pin.slash" : "pin")
            }
            Button {
                newTitle = conversation.title
                renameID = conversation.id
            } label: {
                Label(t("common.rename"), systemImage: "pencil")
            }
            Button {
                UIPasteboard.general.string = ConversationExporter.text(conversation)
                ToastCenter.shared.show(.success, "Conversation copiée")
            } label: {
                Label("Copier la conversation", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                deleteID = conversation.id
            } label: {
                Label(t("common.delete"), systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                store.togglePin(conversation.id)
            } label: {
                Label(conversation.pinned ? "Désépingler" : "Épingler", systemImage: conversation.pinned ? "pin.slash.fill" : "pin.fill")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing) {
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

    private func previewText(_ conversation: Conversation) -> String? {
        if let last = conversation.messages.last {
            let text = last.text.replacingOccurrences(of: "\n", with: " ")
            return text.isEmpty ? (last.images?.isEmpty == false ? "[Photo]" : nil) : text
        }
        return nil
    }

    private var newConversationButton: some View {
        Button {
            openNewConversation()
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

    private static func groupTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(date) { return "Hier" }
        let start = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: Date())
        let days = calendar.dateComponents([.day], from: start, to: today).day ?? 999
        if days < 7 { return "7 derniers jours" }
        if days < 30 { return "30 derniers jours" }
        return "Plus ancien"
    }
}
