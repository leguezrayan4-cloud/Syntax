import SwiftUI

extension Notification.Name {
    /// Ouvre une conversation depuis le panneau (objet : identifiant de la conversation).
    static let syntaxOpenConversation = Notification.Name("syntax.openConversation")
    /// Action sur une conversation (userInfo : "id" et "action" = rename, export, share, delete).
    static let syntaxConversationAction = Notification.Name("syntax.conversationAction")
}

/// Panneau latéral des conversations. Il pousse la conversation vers la droite quand il s'ouvre.
/// Seules les conversations actives s'affichent (pas les supprimées), épinglées en premier, avec les projets.
struct ConversationDrawer: View {
    @ObservedObject var store: ConversationStore
    let currentID: String

    private var active: [Conversation] {
        store.conversations.filter { !$0.deleted }
    }

    private func ordered(_ list: [Conversation]) -> [Conversation] {
        list.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.updatedAt > b.updatedAt
        }
    }

    private var loose: [Conversation] {
        ordered(active.filter { $0.projectId == nil })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !store.projects.isEmpty {
                        sectionTitle("Projets")
                        ForEach(store.projects) { project in
                            DisclosureGroup {
                                ForEach(ordered(store.conversations(in: project).filter { !$0.deleted })) { conversation in
                                    row(conversation)
                                }
                            } label: {
                                Label(project.name, systemImage: "folder")
                                    .font(.system(size: 14))
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                    sectionTitle("Conversations")
                    ForEach(loose) { conversation in
                        row(conversation)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 300)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Rectangle().fill(.ultraThinMaterial).ignoresSafeArea())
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
