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

/// Page d'un projet : statut de partage, membres, conversations du projet.
struct ProjectDetailView: View {
    let projectId: String
    @ObservedObject var store: ConversationStore
    @Environment(\.dismiss) private var dismiss

    @State private var newMember = ""
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDelete = false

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
                List {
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
                    } footer: {
                        Text("Les conversations du projet sont partagées avec les membres ajoutés.")
                    }

                    if project.isShared {
                        Section {
                            ForEach(project.members, id: \.self) { member in
                                Label(member == "local-user" ? "Vous" : member, systemImage: "person.circle")
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        if member != "local-user" {
                                            Button(role: .destructive) {
                                                store.banMember(member, from: projectId)
                                            } label: {
                                                Label("Bannir", systemImage: "nosign")
                                            }
                                            Button {
                                                store.removeMember(member, from: projectId)
                                            } label: {
                                                Label("Exclure", systemImage: "person.fill.xmark")
                                            }
                                            .tint(.orange)
                                        }
                                    }
                            }
                            HStack {
                                TextField("Nom ou e-mail", text: $newMember)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                Button("Ajouter") {
                                    store.addMember(newMember, to: projectId)
                                    newMember = ""
                                }
                                .disabled(newMember.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        } header: {
                            Text("Membres")
                        }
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
                        Text("Conversations")
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle(project.name)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button {
                                renameText = project.name
                                showRename = true
                            } label: {
                                Label(t("common.rename"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                showDelete = true
                            } label: {
                                Label(t("common.delete"), systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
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
}
