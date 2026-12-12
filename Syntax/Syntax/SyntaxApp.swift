import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store = ConversationStore()

    init() { Notifier.setup() }

    var body: some Scene {
        WindowGroup {
            TabView {
                ConversationListView(store: store)
                    .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
                SettingsView()
                    .tabItem { Label("Réglages", systemImage: "gearshape") }
            }
            .tint(.orange)
            .preferredColorScheme(.dark)
            .overlay(alignment: .topTrailing) { ToastOverlay() }
            .onAppear { Notifier.requestPermission() }
        }
    }
}
