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

    // Temps écoulé depuis la dernière interaction, format "il y a X minutes"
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

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.visible.isEmpty {
                    // État vide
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
                        Button {
                            guard !isEditing else { return }
                            withAnimation { path = [ChatRoute(id: store.create())] }
                            Haptics.play(.navigation)
                        } label: {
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
                } else {
                    // Liste des conversations
                    List(selection: isEditing ? $selection : .constant(Set<String>())) {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.items) { conversation in
                                    NavigationLink(value: ChatRoute(id: conversation.id)) {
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
                                                if let last = conversation.messages.last {
                                                    let text = last.text.replacingOccurrences(of: "\n", with: " ")
                                                    if !text.isEmpty {
                                                        Text(text)
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                            .lineLimit(1)
                                                    } else if last.images?.isEmpty == false {
                                                        Text("[Photo]")
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                Text(timeSince(conversation))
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
            if UserDefaults.standard.bool(forKey: "pendingNewConversation") {
                UserDefaults.standard.set(false, forKey: "pendingNewConversation")
                openNewConversation()
            }
        }
        // Barre du bas
        .safeAreaInset(edge: .bottom) {
            Group {
                if !isEditing {
                    Button {
                        guard !isEditing else { return }
                        withAnimation { path = [ChatRoute(id: store.create())] }
                        Haptics.play(.navigation)
                    } label: {
                        Label(t("list.new"), systemImage: "plus")
                    }
                    .buttonStyle(GradientCapsuleButtonStyle())
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                } else if !selection.isEmpty {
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
                            Label("\(t("list.delete.selected")) (\(selection.count))", systemImage: "trash")
                        }
                        .buttonStyle(GradientCapsuleButtonStyle())
                        .tint(.red)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    .background(.ultraThinMaterial)
                } else {
                    EmptyView()
                }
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
        let queryClean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !queryClean.isEmpty else {
            Text(text)
            return
        }
        var attributed = AttributedString(text)
        let rangeStart = text.startIndex
        var searchRange: Range<String.Index> = rangeStart..<text.endIndex
        while let found = text.range(
            of: queryClean,
            options: .caseInsensitive,
            range: searchRange,
            locale: nil
        ) {
            let nsRange = NSRange(found, in: text)
            if let attrRange = Range(nsRange, in: attributed) {
                attributed[attrRange].foregroundColor = highlightColor
                attributed[attrRange].font = .headline.weight(.semibold)
            }
            searchRange = found.upperBound..<text.endIndex
        }
        Text(attributed)
    }
}