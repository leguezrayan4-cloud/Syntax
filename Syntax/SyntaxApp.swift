import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store = ConversationStore()

    init() {
        Notifier.setup()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                ConversationListView(store: store)
                    .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
                SettingsView()
                    .tabItem { Label("Paramètres", systemImage: "gearshape") }
            }
            .tint(.yellow)
            .preferredColorScheme(.dark)
            .onAppear {
                Notifier.requestPermission()
            }
        }
    }
}
