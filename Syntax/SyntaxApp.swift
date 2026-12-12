import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store = ConversationStore()

    var body: some Scene {
        WindowGroup {
            ConversationListView(store: store)
                .preferredColorScheme(.dark)
        }
    }
}
