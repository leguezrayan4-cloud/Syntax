import SwiftUI

extension Notification.Name {
    /// Ouvre une conversation depuis le panneau (objet : identifiant de la conversation).
    static let syntaxOpenConversation = Notification.Name("syntax.openConversation")
}

/// Panneau à gauche de la conversation : la liste des chats, sans quitter la discussion.
struct ConversationDrawer: View {
    @ObservedObject var store: ConversationStore
    let currentID: String
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(alignment: .leading, spacing: 12) {
                Button {
                    NotificationCenter.default.post(name: .syntaxNewConversation, object: nil)
                    onClose()
                } label: {
                    Label("Nouvelle conversation", systemImage: "square.and.pencil")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.1)))
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(store.conversations, id: \.id) { conversation in
                            let isCurrent = conversation.id == currentID
                            Button {
                                NotificationCenter.default.post(name: .syntaxOpenConversation, object: conversation.id)
                                onClose()
                            } label: {
                                Text(conversation.title)
                                    .font(.system(size: 14, weight: isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? Theme.accent : Color.primary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 10)
                                    .padding(.horizontal, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(isCurrent ? Color.white.opacity(0.08) : Color.clear)
                                    )
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 280)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Rectangle().fill(.ultraThinMaterial).ignoresSafeArea())
        }
    }
}
