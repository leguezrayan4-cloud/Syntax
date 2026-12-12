import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store: ConversationStore
    @State private var tabBarHidden = false
    @State private var selectedTab = 0
    @AppStorage("darkAppearance") private var darkAppearance = true
    private let sync: SyncService

    init() {
        Notifier.setup()
        let store = ConversationStore()
        _store = StateObject(wrappedValue: store)
        sync = SyncService(store: store)
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                TabView(selection: $selectedTab) {
                    ConversationListView(store: store, tabBarHidden: $tabBarHidden)
                        .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
                        .tag(0)
                    SettingsView()
                        .environmentObject(store)
                        .tabItem { Label(t("settings.title"), systemImage: "gearshape") }
                        .tag(1)
                }
                .tint(.orange)
                // Barre d'onglets masquée pendant une conversation (section F/I).
                .toolbar(tabBarHidden ? .hidden : .visible, for: .tabBar)
                // Balayage horizontal entre les deux onglets principaux (section I).
                .gesture(
                    DragGesture(minimumDistance: 40)
                        .onEnded { value in
                            guard !tabBarHidden else { return }
                            if value.translation.width < -60 { selectedTab = min(selectedTab + 1, 1) }
                            if value.translation.width > 60 { selectedTab = max(selectedTab - 1, 0) }
                        }
                )

                ToastOverlay()
            }
            .preferredColorScheme(darkAppearance ? .dark : .light)
            .environmentObject(store)
            .onAppear {
                Notifier.requestPermission()
                sync.start()
                Task { await store.pull() }
            }
        }
    }
}
