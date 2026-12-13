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
    @State private var showMoveToProject = false

    private struct Section2: Identifiable {
        let id: String
        let title: String
        let items: [Conversation]
    }

    // MARK: - Données

    private var filtered: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = store.visible
        guard !query.isEmpty else { return visible }
        return visible.filter { conversation in
            if conversation.title.localizedCaseInsensitiveContains(query) { return true }
            return conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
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

    private var deleteSelectedTitle: String {
        "\(t("list.delete.selected")) (\(selection.count))"
    }

    // MARK: - Corps

    var body: some View {
        NavigationStack(path: $path) {
            content
        }
        .searchable(text: $searchText, prompt: t("list.search"))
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
            consumePendingNewConversation()
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .toolbar {
            editToolbarItem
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
            Button(t("common.cancel"), role: .cancel) {}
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
        .confirmationDialog("Déplacer vers un projet", isPresented: $showMoveToProject, titleVisibility: .visible) {
            ForEach(store.projects) { project in
                Button(project.name) {
                    store.addConversations(Array(selection), to: project.id)
                    selection.removeAll()
                    isEditing = false
                    showMoveToProject = false
                }
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
    }

    /// Contenu principal : état vide ou liste selon la présence de conversations.
    @ViewBuilder
    private var content: some View {
        if store.visible.isEmpty {
            emptyState
        } else {
            conversationList
        }
    }

    // MARK: - État vide

    private var emptyState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 40)
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 86, height: 86)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.gradient)
            }
            VStack(spacing: 6) {
                Text("Aucune conversation")
                    .font(.title3.weight(.semibold))
                Text("Appuyez sur + pour commencer une nouvelle conversation.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button(action: openNewConversation) {
                Label("Nouvelle conversation", systemImage: "plus")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Theme.gradient)
                    .clipShape(Capsule())
            }
            .padding(.top, 16)
            Spacer(minLength: 20)
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Liste

    private var conversationList: some View {
        List(selection: isEditing ? $selection : .constant(Set<String>())) {
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { conversation in
                        row(for: conversation)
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

    private func row(for conversation: Conversation) -> some View {
        NavigationLink(value: ChatRoute(id: conversation.id)) {
            conversationLabel(conversation)
        }
        .tag(conversation.id)
        .contextMenu {
            Button {
                store.togglePin(conversation.id)
            } label: {
                Label(conversation.pinned ? "Désépingler" : "Épingler",
                      systemImage: conversation.pinned ? "pin.slash" : "pin")
            }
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
        .swipeActions(edge: .leading) {
            Button {
                store.togglePin(conversation.id)
            } label: {
                Label(conversation.pinned ? "Désépingler" : "Épingler",
                      systemImage: conversation.pinned ? "pin.slash.fill" : "pin.fill")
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

    private func conversationLabel(_ conversation: Conversation) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if conversation.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    HighlightedText(
                        text: conversation.title,
                        query: searchText,
                        highlightColor: Theme.accent
                    )
                    .font(.headline)
                    .lineLimit(1)
                }
                if let preview = previewText(for: conversation) {
                    Text(preview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(timeSince(conversation))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    /// Aperçu du dernier message : son texte, ou « [Photo] » si seulement des images.
    private func previewText(for conversation: Conversation) -> String? {
        guard let last = conversation.messages.last else { return nil }
        let text = last.text.replacingOccurrences(of: "\n", with: " ")
        if !text.isEmpty { return text }
        if last.images?.isEmpty == false { return "[Photo]" }
        return nil
    }

    // Temps écoulé depuis la dernière interaction, format « il y a X minutes ».
    private func timeSince(_ conversation: Conversation) -> String {
        let interval = Date().timeIntervalSince(conversation.lastInteractionAt)
        let minutes = Int(interval / 60)
        if minutes < 1 { return "Il y a moins d'une minute" }
        if minutes == 1 { return "Il y a 1 minute" }
        if minutes < 60 { return "Il y a \(minutes) minutes" }
        let hours = minutes / 60
        if hours == 1 { return "Il y a 1 heure" }
        if hours < 24 { return "Il y a \(hours) heures" }
        let days = hours / 24
        return "Il y a \(days) jour\(days > 1 ? "s" : "")"
    }

    // MARK: - Barre du bas

    @ViewBuilder
    private var bottomBar: some View {
        if !isEditing {
            newConversationButton
        } else if !selection.isEmpty {
            selectionActions
        } else {
            EmptyView()
        }
    }

    private var newConversationButton: some View {
        Button(action: openNewConversation) {
            Label(t("list.new"), systemImage: "plus")
        }
        .buttonStyle(GradientCapsuleButtonStyle())
        .padding(.horizontal)
        .padding(.bottom, 6)
    }

    private var selectionActions: some View {
        HStack(spacing: 12) {
            if !store.projects.isEmpty {
                Button {
                    showMoveToProject = true
                } label: {
                    Label("Déplacer vers projet", systemImage: "folder.fill.badge.plus")
                }
                .buttonStyle(GradientCapsuleButtonStyle())
            }
            Button(role: .destructive) {
                showDeleteSelected = true
            } label: {
                Label(deleteSelectedTitle, systemImage: "trash")
            }
            .buttonStyle(GradientCapsuleButtonStyle())
            .tint(.red)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    // MARK: - Barre de navigation

    private var editToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(action: toggleEditing) {
                Text(isEditing ? t("list.done") : t("list.edit"))
            }
        }
    }

    // MARK: - Actions

    private func toggleEditing() {
        withAnimation {
            isEditing.toggle()
            if !isEditing { selection.removeAll() }
        }
        Haptics.play(.navigation)
    }

    private func openNewConversation() {
        guard !isEditing else { return }
        withAnimation { path = [ChatRoute(id: store.create())] }
        Haptics.play(.navigation)
    }

    private func consumePendingNewConversation() {
        guard UserDefaults.standard.bool(forKey: "pendingNewConversation") else { return }
        UserDefaults.standard.set(false, forKey: "pendingNewConversation")
        openNewConversation()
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

/// Met en surbrillance les lettres de `query` présentes dans `text`.
struct HighlightedText: View {
    let text: String
    let query: String
    let highlightColor: Color

    var body: some View {
        Text(highlightedString)
    }

    /// Chaîne construite hors du `body` : pas de `return` ni de logique
    /// dans le constructeur de vues.
    private var highlightedString: AttributedString {
        var attributed = AttributedString(text)
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return attributed }

        var searchRange: Range<String.Index> = text.startIndex..<text.endIndex
        while let found = text.range(
            of: clean,
            options: .caseInsensitive,
            range: searchRange,
            locale: nil
        ) {
            if let attrRange = Range(NSRange(found, in: text), in: attributed) {
                attributed[attrRange].foregroundColor = highlightColor
                attributed[attrRange].font = .headline.weight(.semibold)
            }
            searchRange = found.upperBound..<text.endIndex
        }
        return attributed
    }
}
