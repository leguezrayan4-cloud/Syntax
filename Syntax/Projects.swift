import SwiftUI

/// Badge de statut d'un projet : « Partagé » en vert, « Normal » sinon.
struct ProjectStatusBadge: View {
    let isShared: Bool

    var body: some View {
        Text(isShared ? "Partagé" : "Normal")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isShared ? Color.white : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(isShared ? Color.green : Color.secondary.opacity(0.15))
            )
    }
}

/// Page d'un projet : partage, membres et rôles, invitations, conversations.
struct ProjectDetailView: View {
    let projectId: String
    @ObservedObject var store: ConversationStore
    @Environment(\.dismiss) private var dismiss

    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDelete = false
    @State private var inviteRole = "reader"
    /// Durée de l'invitation en heures (0 = jamais).
    @State private var inviteHours: Double = 72
    @State private var inviteCode: String?
    @State private var inviteError: String?

    // Sélection multiple sur les conversations du projet (retirer / supprimer en groupe).
    @State private var isEditingConversations = false
    @State private var selection: Set<String> = []
    @State private var showRemoveSelected = false
    @State private var showDeleteSelected = false

    private var project: Project? {
        store.project(projectId)
    }

    private var projectConversations: [Conversation] {
        guard let project else { return [] }
        return store.conversations(in: project)
    }

    var body: some View {
        Group {
            if let project {
                List(selection: isEditingConversations ? $selection : .constant(Set<String>())) {
                    Section {
                        Toggle(isOn: Binding(
                            get: { project.isShared },
                            set: { _ in store.toggleProjectShared(projectId) }
                        )) {
                            HStack {
                                Text("Partager le projet")
                                Spacer()
                                ProjectStatusBadge(isShared: project.isShared)
                            }
                        }
                        .disabled(!project.canManage)
                    } footer: {
                        Text(project.canManage
                             ? "Quand le projet est partagé, ses conversations sont visibles par ses membres selon leur rôle."
                             : "Seuls le propriétaire et les administrateurs peuvent changer le partage.")
                    }

                    Section {
                        ForEach(project.members) { member in
                            memberRow(member, in: project)
                        }
                    } header: {
                        Text("Membres")
                    }

                    if project.canManage {
                        inviteSection(for: project)
                    }

                    Section {
                        if projectConversations.isEmpty {
                            Text("Aucune conversation dans ce projet.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(projectConversations) { conversation in
                            NavigationLink(value: AppRoute.chat(ChatRoute(id: conversation.id))) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(conversation.title)
                                        .font(.headline)
                                        .lineLimit(1)
                                    if project.isShared {
                                        ProjectStatusBadge(isShared: true)
                                    }
                                }
                            }
                            .tag(conversation.id)
                            .swipeActions(edge: .trailing) {
                                Button {
                                    store.removeConversationFromProject(conversation.id)
                                } label: {
                                    Label("Retirer", systemImage: "folder.badge.minus")
                                }
                                .tint(.orange)
                            }
                        }
                    } header: {
                        HStack {
                            Text("Conversations")
                            Spacer()
                            // Sélection multiple : retirer ou supprimer plusieurs
                            // conversations du projet d'un coup, comme dans la liste principale.
                            if !projectConversations.isEmpty {
                                Button(isEditingConversations ? t("list.done") : t("list.edit")) {
                                    withAnimation {
                                        isEditingConversations.toggle()
                                        if !isEditingConversations { selection.removeAll() }
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .textCase(nil)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .environment(\.editMode, .constant(isEditingConversations ? .active : .inactive))
                .safeAreaInset(edge: .bottom) {
                    if isEditingConversations {
                        VStack(spacing: 10) {
                            if !selection.isEmpty {
                                HStack(spacing: 12) {
                                    Button {
                                        showRemoveSelected = true
                                    } label: {
                                        Label("Retirer (\(selection.count))", systemImage: "folder.badge.minus")
                                    }
                                    .buttonStyle(GradientCapsuleButtonStyle())
                                    if project.role == "owner" {
                                        Button(role: .destructive) {
                                            showDeleteSelected = true
                                        } label: {
                                            Label("\(t("common.delete")) (\(selection.count))", systemImage: "trash")
                                        }
                                        .buttonStyle(DestructiveCapsuleButtonStyle())
                                    }
                                }
                            }
                            if !projectConversations.isEmpty {
                                Button {
                                    let allIDs = Set(projectConversations.map(\.id))
                                    selection = (selection.count >= allIDs.count) ? [] : allIDs
                                } label: {
                                    let allSelected = selection.count >= projectConversations.count
                                    Label(
                                        allSelected ? "Tout désélectionner" : "Tout sélectionner",
                                        systemImage: allSelected ? "checkmark.circle.fill" : "checkmark.circle"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                    }
                }
                .confirmationDialog("Retirer ces conversations du projet ?", isPresented: $showRemoveSelected, titleVisibility: .visible) {
                    Button("Retirer", role: .destructive) {
                        for id in selection { store.removeConversationFromProject(id) }
                        selection.removeAll()
                        isEditingConversations = false
                    }
                    Button(t("common.cancel"), role: .cancel) {}
                } message: {
                    Text("Elles reviennent dans ta liste principale, rien n'est supprimé.")
                }
                .confirmationDialog(t("common.delete"), isPresented: $showDeleteSelected, titleVisibility: .visible) {
                    Button(t("common.delete"), role: .destructive) {
                        store.delete(selection)
                        selection.removeAll()
                        isEditingConversations = false
                    }
                    Button(t("common.cancel"), role: .cancel) {}
                } message: {
                    Text("Cette action est définitive.")
                }
                .navigationTitle(project.name)
                .toolbar {
                    if project.canManage {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button {
                                    renameText = project.name
                                    showRename = true
                                } label: {
                                    Label(t("common.rename"), systemImage: "pencil")
                                }
                                if project.role == "owner" {
                                    Button(role: .destructive) {
                                        showDelete = true
                                    } label: {
                                        Label(t("common.delete"), systemImage: "trash")
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    }
                }
            } else {
                Text("Projet introuvable.")
                    .foregroundStyle(.secondary)
            }
        }
        .alert(t("common.rename"), isPresented: $showRename) {
            TextField("Nom du projet", text: $renameText)
            Button(t("common.save")) {
                store.renameProject(projectId, to: renameText)
            }
            Button(t("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog("Supprimer ce projet ?", isPresented: $showDelete, titleVisibility: .visible) {
            Button(t("common.delete"), role: .destructive) {
                store.deleteProject(projectId)
                dismiss()
            }
            Button(t("common.cancel"), role: .cancel) {}
        } message: {
            Text("Les conversations du projet ne sont pas supprimées ; elles reviennent dans la liste principale.")
        }
    }

    @ViewBuilder
    private func memberRow(_ member: ProjectMember, in project: Project) -> some View {
        HStack {
            Label(member.name, systemImage: member.role == "owner" ? "crown" : "person.circle")
            Spacer()
            Text(member.roleTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if project.canManage && member.role != "owner" {
                Button(role: .destructive) {
                    store.banMember(member.id, from: projectId)
                } label: {
                    Label("Bannir", systemImage: "nosign")
                }
                Button {
                    store.removeMember(member.id, from: projectId)
                } label: {
                    Label("Exclure", systemImage: "person.fill.xmark")
                }
                .tint(.orange)
            }
        }
        .contextMenu {
            if project.canManage && member.role != "owner" {
                // Un administrateur ne peut pas changer le rôle d'un autre administrateur.
                if project.role == "owner" || member.role != "admin" {
                    Menu("Changer le rôle") {
                        ForEach(roleOptions(for: project), id: \.value) { option in
                            Button(option.title) {
                                store.setMemberRole(member.id, in: projectId, role: option.value)
                            }
                        }
                    }
                }
            }
        }
    }

    private struct RoleOption: Hashable {
        let value: String
        let title: String
    }

    private func roleOptions(for project: Project) -> [RoleOption] {
        var options: [RoleOption] = []
        if project.role == "owner" {
            options.append(RoleOption(value: "admin", title: "Administrateur"))
        }
        options.append(RoleOption(value: "editor", title: "Éditeur"))
        options.append(RoleOption(value: "commenter", title: "Commentateur"))
        options.append(RoleOption(value: "reader", title: "Lecteur"))
        return options
    }

    private func inviteSection(for project: Project) -> some View {
        Section {
            Picker("Expiration du lien", selection: $inviteHours) {
                Text("10 minutes").tag(1.0 / 6.0)
                Text("1 heure").tag(1.0)
                Text("24 heures").tag(24.0)
                Text("48 heures").tag(48.0)
                Text("72 heures").tag(72.0)
                Text("Jamais").tag(0.0)
            }
            Picker("Rôle de la personne", selection: $inviteRole) {
                if project.role == "owner" {
                    Text("Administrateur").tag("admin")
                }
                Text("Éditeur").tag("editor")
                Text("Commentateur").tag("commenter")
                Text("Lecteur").tag("reader")
            }
            Button {
                Task {
                    do {
                        inviteCode = try await store.createInvitation(projectId: projectId, role: inviteRole, hours: inviteHours)
                        inviteError = nil
                    } catch {
                        inviteError = error.localizedDescription
                    }
                }
            } label: {
                Label("Créer un code d'invitation", systemImage: "person.badge.plus")
            }
            if let code = inviteCode {
                Text(code)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                ShareLink(item: "Rejoins mon projet « \(project.name) » sur Syntax avec ce code : \(code)") {
                    Label("Partager le code", systemImage: "square.and.arrow.up")
                }
            }
            if let inviteError {
                Text(inviteError)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Inviter")
        } footer: {
            Text("Le code est valable 72 heures. La personne le saisit dans Chats > Rejoindre un projet.")
        }
    }
}
