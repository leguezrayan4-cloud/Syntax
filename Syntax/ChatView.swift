import SwiftUI

struct ChatView: View {
    let conversationID: UUID
    @ObservedObject var store: ConversationStore
    @StateObject private var session: ChatSession
    @State private var input = ""

    init(conversationID: UUID, store: ConversationStore) {
        self.conversationID = conversationID
        _store = ObservedObject(wrappedValue: store)
        _session = StateObject(wrappedValue: ChatSession(conversationID: conversationID, store: store))
    }

    private var messages: [DisplayMessage] {
        store.conversation(conversationID)?.messages ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(messages) { message in
                        bubble(message)
                    }
                    if session.busy {
                        ProgressView().tint(.yellow)
                    }
                    if let error = session.errorText {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                .padding()
            }

            HStack(spacing: 10) {
                TextField("Écris ta question", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)))
                Button {
                    let text = input
                    input = ""
                    Task { await session.send(text) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.yellow)
                }
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || session.busy)
            }
            .padding()
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.12).ignoresSafeArea())
        .navigationTitle(store.conversation(conversationID)?.title ?? "Conversation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bubble(_ message: DisplayMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            Text(message.text)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(message.role == .user ? Color.yellow.opacity(0.25) : Color.white.opacity(0.08))
                )
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }
}
