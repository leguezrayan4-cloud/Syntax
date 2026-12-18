import SwiftUI

extension Notification.Name {
    /// Ouvre une conversation depuis le panneau (objet : identifiant de la conversation).
    static let syntaxOpenConversation = Notification.Name("syntax.openConversation")
    /// Action sur une conversation (userInfo : "id" et "action" = rename, export, share, delete).
    static let syntaxConversationAction = Notification.Name("syntax.conversationAction")
}

/// Panneau latéral des conversations. Il pousse la conversation vers la droite quand il s'ouvre.
/// Seules les conversations actives s'affichent, épinglées en premier. Toucher un projet l'ouvre
/// et affiche ses conversations.
struct ConversationDrawer: View {
    @ObservedObject var store: ConversationStore
    let currentID: String
    /// Plein écran : utilisé comme écran d'accueil quand aucune conversation n'est ouverte.
    var fullScreen: Bool = false
    /// Projet ouvert dans le panneau (nil = vue générale).
    @State private var openedProjectID: String?
    @State private var showNewProject = false
    @ObservedObject private var accountSession = AccountSession.shared
    @State private var showProfile = false
    @State private var showAppSettings = false
    @State private var newProjectName = ""

    private var openedProject: Project? {
        guard let id = openedProjectID else { return nil }
        return store.projects.first { $0.id == id }
    }

    private func ordered(_ list: [Conversation]) -> [Conversation] {
        list.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.updatedAt > b.updatedAt
        }
    }

    private var activeLoose: [Conversation] {
        ordered(store.conversations.filter { !$0.deleted && $0.projectId == nil })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let project = openedProject {
                projectHeader(project)
            } else {
                Button {
                    NotificationCenter.default.post(name: .syntaxNewConversation, object: nil)
                } label: {
                    Label("Nouvelle conversation", systemImage: "square.and.pencil")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }

            if openedProject == nil {
                Button {
                    newProjectName = ""
                    showNewProject = true
                } label: {
                    Label("Nouveau projet", systemImage: "folder.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let project = openedProject {
                        let items = ordered(store.conversations(in: project).filter { !$0.deleted })
                        if items.isEmpty {
                            Text("Aucune conversation dans ce projet.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                        }
                        ForEach(items) { conversation in
                            row(conversation)
                        }
                    } else {
                        if !store.projects.isEmpty {
                            sectionTitle("Projets")
                            ForEach(store.projects) { project in
                                Button {
                                    withAnimation(.easeOut(duration: 0.2)) { openedProjectID = project.id }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "folder")
                                        Text(project.name)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .font(.system(size: 14))
                                    .foregroundStyle(.primary)
                                    .padding(.vertical, 10)
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        sectionTitle("Conversations")
                        ForEach(activeLoose) { conversation in
                            row(conversation)
                        }
                        if !store.trash.isEmpty {
                            sectionTitle("Corbeille")
                            Text("Conservée 30 jours")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                            ForEach(store.trash) { conversation in
                                trashRow(conversation)
                            }
                        }
                    }
                }
            }
            if !fullScreen {
                accountBottomRow
            }
        }
        .sheet(isPresented: $showAppSettings) {
            NavigationStack {
                SettingsView(onClose: { showAppSettings = false })
                    .environmentObject(store)
            }
        }
        .sheet(isPresented: $showProfile) {
            ProfileView()
                .environmentObject(store)
        }
        .alert("Nouveau projet", isPresented: $showNewProject) {
            TextField("Nom du projet", text: $newProjectName)
            Button("Créer") {
                let name = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { store.createProject(name: name) }
            }
            Button("Annuler", role: .cancel) {}
        }
        .padding(16)
        .frame(maxWidth: fullScreen ? CGFloat.infinity : CGFloat(300), maxHeight: .infinity, alignment: .top)
        .background(
            Rectangle()
                .fill(fullScreen ? AnyShapeStyle(Theme.backgroundGradient) : AnyShapeStyle(.ultraThinMaterial))
                .ignoresSafeArea()
        )
    }

    /// Ligne du compte en bas du panneau : le compte ouvre le profil, l'engrenage ouvre les réglages.
    private var accountBottomRow: some View {
        let name = accountSession.user?.username ?? accountSession.user?.name ?? "Mon compte"
        return HStack(spacing: 10) {
            Button {
                showProfile = true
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
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private func projectHeader(_ project: Project) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { openedProjectID = nil }
            } label: {
                Label("Projets", systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
            Text(project.name)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
            .padding(.horizontal, 4)
    }

    private func row(_ conversation: Conversation) -> some View {
        let isCurrent = conversation.id == currentID
        return Button {
            open(conversation)
        } label: {
            HStack(spacing: 6) {
                if conversation.pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(conversation.title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if conversation.locked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 14, weight: isCurrent ? .semibold : .regular))
            .foregroundStyle(isCurrent ? Theme.accent : Color.primary)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isCurrent ? Color.white.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { actions(for: conversation) }
    }

    /// Ligne de la corbeille : titre, date de suppression et bouton « Restaurer ».
    private func trashRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(conversation.title)
                    .lineLimit(1)
                Text("Supprimée le \(Self.trashDateFormatter.string(from: conversation.deletedAt ?? conversation.updatedAt))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                store.restore(conversation.id)
                ToastCenter.shared.show(.success, "Conversation restaurée")
            } label: {
                Text("Restaurer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            Button(role: .destructive) {
                store.deleteForever(conversation.id)
                ToastCenter.shared.show(.success, "Conversation supprimée définitivement")
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 14))
        .foregroundStyle(.primary)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
    }

    private static let trashDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    /// Mêmes options que le menu « … » du chat, quel que soit l'endroit où l'on appuie.
    @ViewBuilder
    private func actions(for conversation: Conversation) -> some View {
        Button {
            store.togglePin(conversation.id)
        } label: {
            Label(conversation.pinned ? "Désépingler" : "Épingler",
                  systemImage: conversation.pinned ? "pin.slash" : "pin")
        }
        Button {
            store.toggleLock(conversation.id)
        } label: {
            Label(conversation.locked ? "Déverrouiller la conversation" : "Verrouiller la conversation",
                  systemImage: conversation.locked ? "lock.open" : "lock")
        }
        Button {
            perform(conversation, "rename")
        } label: {
            Label("Renommer", systemImage: "pencil")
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
            perform(conversation, "share")
        } label: {
            Label("Partager en lecture seule", systemImage: "link")
        }
        Button {
            perform(conversation, "export")
        } label: {
            Label("Exporter", systemImage: "square.and.arrow.down")
        }
        Divider()
        Button(role: .destructive) {
            perform(conversation, "delete")
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
    }

    private func open(_ conversation: Conversation) {
        guard conversation.id != currentID else { return }
        NotificationCenter.default.post(name: .syntaxOpenConversation, object: conversation.id)
    }

    /// Les actions qui passent par la conversation ouverte : on l'ouvre d'abord si besoin.
    private func perform(_ conversation: Conversation, _ action: String) {
        if conversation.id == currentID {
            post(conversation.id, action)
        } else {
            open(conversation)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                post(conversation.id, action)
            }
        }
    }

    private func post(_ id: String, _ action: String) {
        NotificationCenter.default.post(
            name: .syntaxConversationAction,
            object: nil,
            userInfo: ["id": id, "action": action]
        )
    }
}
