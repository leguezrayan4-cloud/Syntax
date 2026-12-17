import Combine
import SwiftUI
import UIKit

struct ChatRoute: Hashable {
    let id: String
    var prompt: String? = nil
}

/// Destinations de la pile de navigation : une conversation ou un projet.
enum AppRoute: Hashable {
    case chat(ChatRoute)
    case project(String)
}

struct ConversationListView: View {
    @ObservedObject var store: ConversationStore
    @Binding var tabBarHidden: Bool
    @State private var path: [AppRoute] = []
    @ObservedObject private var accountSession = AccountSession.shared
    @State private var showSettings = false
    @State private var showAppSettings = false
    @State private var renameID: String?
    @State private var newTitle = ""
    @State private var deleteID: String?
    @State private var searchText = ""
    @State private var isEditing = false
    @State private var selection: Set<String> = []
    @State private var showDeleteSelected = false
    @State private var showMoveToProject = false
    @State private var showNewProject = false
    @State private var newProjectName = ""
    @State private var showJoin = false
    @State private var expandedProjects: Set<String> = []
    @State private var joinCode = ""
    @State private var projectRenameID: String?
    @State private var projectRenameName = ""
    @State private var projectDeleteID: String?

    private struct Section2: Identifiable {
        let id: String
        let title: String
        let items: [Conversation]
    }

    /// Seules les conversations hors projet apparaissent ici : celles d'un projet
    /// sont dans la page du projet.
    private var filtered: [Conversation] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = store.unassignedConversations
        guard !query.isEmpty else { return visible }
        return visible.filter { conversation in
            if conversation.title.localizedCaseInsensitiveContains(query) { return true }
            // Le contenu d'une conversation verrouillée ne se retrouve pas par la recherche.
            if conversation.locked { return false }
            return conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    private var filteredProjects: [Project] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.projects }
        return store.projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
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

    private var renameBinding: Binding<Bool> {
        Binding(get: { renameID != nil }, set: { if !$0 { renameID = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } })
    }

    private var projectRenameBinding: Binding<Bool> {
        Binding(get: { projectRenameID != nil }, set: { if !$0 { projectRenameID = nil } })
    }

    private var projectDeleteBinding: Binding<Bool> {
        Binding(get: { projectDeleteID != nil }, set: { if !$0 { projectDeleteID = nil } })
    }

    var body: some View {
        NavigationStack(path: $path) {
            conversationList
                .navigationTitle(t("list.title"))
                .task {
                    // Actualisation directe : on relit le serveur toutes les 20 s tant que la liste est ouverte.
                    while !Task.isCancelled {
                        await store.pull()
                        try? await Task.sleep(nanoseconds: 20_000_000_000)
                    }
                }
                .refreshable {
                    await store.pull()
                }
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .chat(let chat):
                        ChatView(
                            conversationID: chat.id,
                            initialPrompt: chat.prompt,
                            store: store,
                            tabBarHidden: $tabBarHidden
                        )
                    case .project(let id):
                        ProjectDetailView(projectId: id, store: store)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .syntaxOpenConversation)) { note in
                    guard let id = note.object as? String else { return }
                    path = []
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        path = [.chat(ChatRoute(id: id))]
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .syntaxNewConversation)) { _ in
                    openNewConversation()
                }
                .onAppear {
                    // La liste redevient visible une fois le retour terminé : la barre revient à ce moment-là.
                    tabBarHidden = false
                    if UserDefaults.standard.bool(forKey: "pendingNewConversation") {
                        UserDefaults.standard.set(false, forKey: "pendingNewConversation")
                        openNewConversation()
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    accountRow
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
                .sheet(isPresented: $showAppSettings) {
                    NavigationStack {
                        SettingsView(onClose: { showAppSettings = false })
                            .environmentObject(store)
                    }
                }
                .sheet(isPresented: $showSettings) {
                    if accountSession.isSignedIn {
                        ProfileView()
                            .environmentObject(store)
                    } else {
                        NavigationStack {
                            AccountSettingsView()
                        }
                    }
                }
                .alert(t("common.rename"), isPresented: renameBinding) {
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
                .alert("Rejoindre un projet", isPresented: $showJoin) {
                    TextField("Code d'invitation", text: $joinCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Rejoindre") {
                        let code = joinCode.trimmingCharacters(in: .whitespacesAndNewlines)
                        joinCode = ""
                        Task {
                            do {
                                try await store.acceptInvitation(code: code)
                                ToastCenter.shared.show(.success, "Projet rejoint")
                                Haptics.play(.success)
                            } catch {
                                ToastCenter.shared.show(.error, error.localizedDescription)
                            }
                        }
                    }
                    Button(t("common.cancel"), role: .cancel) { joinCode = "" }
                }
                .alert("Nouveau projet", isPresented: $showNewProject) {
                    TextField("Nom du projet", text: $newProjectName)
                    Button(t("common.save")) {
                        store.createProject(name: newProjectName.trimmingCharacters(in: .whitespacesAndNewlines))
                        newProjectName = ""
                        Haptics.play(.success)
                    }
                    Button(t("common.cancel"), role: .cancel) { newProjectName = "" }
                }
                .alert(t("common.rename"), isPresented: projectRenameBinding) {
                    TextField("Nom du projet", text: $projectRenameName)
                    Button(t("common.save")) {
                        if let id = projectRenameID {
                            store.renameProject(id, to: projectRenameName)
                        }
                        projectRenameID = nil
                    }
                    Button(t("common.cancel"), role: .cancel) { projectRenameID = nil }
                }
                .confirmationDialog(t("common.delete"), isPresented: deleteBinding, titleVisibility: .visible) {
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
                        }
                    }
                    Button(t("common.cancel"), role: .cancel) {}
                }
                .confirmationDialog("Supprimer ce projet ?", isPresented: projectDeleteBinding, titleVisibility: .visible) {
                    Button(t("common.delete"), role: .destructive) {
                        if let id = projectDeleteID {
                            store.deleteProject(id)
                            Haptics.play(.warning)
                        }
                        projectDeleteID = nil
                    }
                    Button(t("common.cancel"), role: .cancel) {}
                }
        }
    }

    /// Vrai quand il n'y a strictement rien à montrer (ni projet, ni conversation) et
    /// qu'on n'est pas en train de chercher : on affiche un état vide à la place de la liste.
    private var isCompletelyEmpty: Bool {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && store.projects.isEmpty
            && store.unassignedConversations.isEmpty
    }

    /// Accueil : le panneau plein écran (liste, projets). Remplace l'ancienne liste.
    private var conversationList: some View {
        ConversationDrawer(store: store, currentID: "", fullScreen: true)
    }

    private var legacyConversationList: some View {
        List(selection: isEditing ? $selection : .constant(Set<String>())) {
            if !isCompletelyEmpty {
                projectsSection
            }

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
        .scrollContentBackground(.hidden)
        .background(Rectangle().fill(Theme.backgroundGradient).ignoresSafeArea())
        .environment(\.editMode, .constant(isEditing ? .active : .inactive))
        .overlay {
            if isCompletelyEmpty {
                emptyState
            }
        }
    }

    /// Barre fixe, toujours visible, avec le titre « Projets » et un bouton + bien visible
    /// (créer ou rejoindre un projet) : ne défile jamais, contrairement à l'ancien header.
    private var projectsHeader: some View {
        HStack {
            Text("Projets")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Menu {
                Button {
                    showNewProject = true
                } label: {
                    Label("Créer un projet", systemImage: "folder.badge.plus")
                }
                Button {
                    showJoin = true
                } label: {
                    Label("Rejoindre un projet", systemImage: "person.badge.key")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Theme.gradient))
            }
            .disabled(isEditing)
            .opacity(isEditing ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.backgroundGradient)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 44))
                .foregroundStyle(Theme.gradient)
            Text("Aucune conversation pour l'instant")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Appuie sur « \(t("list.new")) » en bas pour démarrer, ou crée un projet pour organiser tes discussions.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                showNewProject = true
            } label: {
                Label("Créer un projet", systemImage: "folder.badge.plus")
            }
            .buttonStyle(GradientCapsuleButtonStyle())
            .padding(.top, 6)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 60) // compense visuellement la barre du bas et la barre « Projets »
    }

    /// Tous les identifiants sélectionnables en mode édition : conversations hors
    /// projet + conversations de chaque projet (visibles grâce au dépliage forcé
    /// pendant l'édition, voir projectsSection).
    private var allSelectableIDs: Set<String> {
        var ids = Set(filtered.map(\.id))
        for project in store.projects {
            ids.formUnion(store.conversations(in: project).map(\.id))
        }
        return ids
    }

    private func toggleSelectAll() {
        let all = allSelectableIDs
        selection = (selection.count >= all.count && !all.isEmpty) ? [] : all
        Haptics.play(.navigation)
    }

    /// Barre du bas : « + Nouveau » hors édition ; « Tout sélectionner » + actions en édition.
    /// Pas de fond ajouté : les boutons gardent uniquement leur dégradé.
    /// Ouvre la conversation, puis lance l'action (partager, exporter) une fois la vue en place.
    private func openAndAct(_ id: String, _ action: String) {
        path = [.chat(ChatRoute(id: id))]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            NotificationCenter.default.post(
                name: .syntaxConversationAction,
                object: nil,
                userInfo: ["id": id, "action": action]
            )
        }
    }

    /// Ligne du compte, en bas : son initiale, son identifiant. Un appui ouvre les réglages.
    private var accountRow: some View {
        let name = accountSession.user?.username ?? accountSession.user?.name ?? "Mon compte"
        return HStack(spacing: 10) {
            Button {
                showSettings = true
            } label: {
                HStack(spacing: 10) {
                    AvatarView(avatar: accountSession.user?.avatar, name: name, size: 34)
                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                showAppSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial))
        .padding(.horizontal)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isEditing {
            VStack(spacing: 10) {
                if !selection.isEmpty {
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
                        .buttonStyle(DestructiveCapsuleButtonStyle())
                    }
                }
                let all = allSelectableIDs
                if !all.isEmpty {
                    Button {
                        toggleSelectAll()
                    } label: {
                        Label(
                            selection.count >= all.count ? "Tout désélectionner" : "Tout sélectionner",
                            systemImage: selection.count >= all.count ? "checkmark.circle.fill" : "checkmark.circle"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        } else {
            Button {
                openNewConversation()
            } label: {
                Label(t("list.new"), systemImage: "plus")
            }
            .buttonStyle(GradientCapsuleButtonStyle())
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private var projectsSection: some View {
        Section {
            if filteredProjects.isEmpty {
                Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Aucun projet pour l'instant. Touche le + ci-dessus pour en créer un."
                     : "Aucun projet ne correspond à ta recherche.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(filteredProjects) { project in
                projectRow(project)
                // Pendant l'édition, on déplie automatiquement pour pouvoir
                // sélectionner les conversations du projet (sinon elles ne sont
                // pas accessibles pour une suppression/déplacement groupé).
                if expandedProjects.contains(project.id) || isEditing {
                    let chats = store.conversations(in: project)
                    if chats.isEmpty {
                        Text("Aucune conversation dans ce projet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 30)
                    }
                    ForEach(chats) { conversation in
                        row(conversation)
                            .padding(.leading, 30)
                    }
                }
            }
        } header: {
            projectsHeader
        }
    }

    /// Cadre d'un projet : flèche pour le dérouler, nom et nombre de conversations,
    /// bouton « Gérer » à droite pour ouvrir la gestion du projet.
    private func projectRow(_ project: Project) -> some View {
        let expanded = expandedProjects.contains(project.id)
        let count = store.conversations(in: project).count
        return HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if expanded {
                        expandedProjects.remove(project.id)
                    } else {
                        expandedProjects.insert(project.id)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 20)
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Theme.gradient)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(count) conversation\(count > 1 ? "s" : "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ProjectStatusBadge(isShared: project.isShared)

            // Bouton bien visible et séparé du reste de la ligne (qui, elle, déplie/replie) :
            // c'est le seul moyen d'ouvrir la gestion du projet (membres, partage, etc.).
            Button {
                path.append(.project(project.id))
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.gradient))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Gérer le projet")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button {
                projectRenameName = project.name
                projectRenameID = project.id
            } label: {
                Label(t("common.rename"), systemImage: "pencil")
            }
            Button {
                store.toggleProjectShared(project.id)
            } label: {
                Label(project.isShared ? "Ne plus partager" : "Partager", systemImage: "person.2")
            }
            if project.role == "owner" {
                Button(role: .destructive) {
                    projectDeleteID = project.id
                } label: {
                    Label(t("common.delete"), systemImage: "trash")
                }
            }
        }
        .swipeActions(edge: .trailing) {
            if project.role == "owner" {
                Button(role: .destructive) {
                    projectDeleteID = project.id
                } label: {
                    Label(t("common.delete"), systemImage: "trash")
                }
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        NavigationLink(value: AppRoute.chat(ChatRoute(id: conversation.id))) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if conversation.locked {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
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
                    if conversation.locked {
                        Text("Conversation verrouillée")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let preview = previewText(conversation) {
                        Text(preview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    // Rafraîchi toutes les 30 secondes pour que « Il y a X » reste juste.
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(timeSince(conversation))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 2)
        }
        .tag(conversation.id)
        .contextMenu {
            Button {
                // Enlever un verrou demande Face ID : sinon n'importe qui tenant le téléphone le pourrait.
                if conversation.locked {
                    Task {
                        if await ChatLock.authenticate() { store.toggleLock(conversation.id) }
                    }
                } else {
                    store.toggleLock(conversation.id)
                }
            } label: {
                Label(conversation.locked ? "Déverrouiller la conversation" : "Verrouiller la conversation", systemImage: conversation.locked ? "lock.open" : "lock")
            }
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
            Menu {
                ForEach(store.projects.filter { $0.id != conversation.projectId }) { project in
                    Button(project.name) {
                        store.addConversations([conversation.id], to: project.id)
                    }
                }
                if conversation.projectId != nil {
                    Button {
                        store.removeConversationFromProject(conversation.id)
                    } label: {
                        Label("Retirer du projet", systemImage: "folder.badge.minus")
                    }
                }
            } label: {
                Label("Ajouter à un projet", systemImage: "folder.badge.plus")
            }
            Button {
                openAndAct(conversation.id, "share")
            } label: {
                Label("Partager en lecture seule", systemImage: "link")
            }
            Button {
                openAndAct(conversation.id, "export")
            } label: {
                Label("Exporter", systemImage: "square.and.arrow.down")
            }
            if !conversation.locked {
            Button(role: .destructive) {
                deleteID = conversation.id
            } label: {
                Label(t("common.delete"), systemImage: "trash")
            }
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
            if !conversation.locked {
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
    }

    private func previewText(_ conversation: Conversation) -> String? {
        if let last = conversation.messages.last {
            let text = last.text.replacingOccurrences(of: "\n", with: " ")
            return text.isEmpty ? (last.images?.isEmpty == false ? "[Photo]" : nil) : text
        }
        return nil
    }

    private func openNewConversation() {
        guard !isEditing else { return }
        withAnimation { path = [.chat(ChatRoute(id: store.create()))] }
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

/// Bouton rouge plein, même forme que GradientCapsuleButtonStyle.
struct DestructiveCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Color.red))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct HighlightedText: View {
    let text: String
    let query: String
    let highlightColor: Color

    var body: some View {
        Text(highlightedString())
    }

    private func highlightedString() -> AttributedString {
        var attributed = AttributedString(text)
        let queryClean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !queryClean.isEmpty else { return attributed }

        var searchRange: Range<String.Index> = text.startIndex..<text.endIndex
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
        return attributed
    }
}
