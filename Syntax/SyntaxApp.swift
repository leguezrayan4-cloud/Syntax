import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store: ConversationStore
    @State private var tabBarHidden = false
    @State private var selectedTab = 0
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSizeOption = TextSizeOption.system.rawValue
    @AppStorage(AppSettings.bottomBarHiddenKey) private var bottomBarHidden = false
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var lock = AppLock.shared
    private let sync: SyncService

    var appearance: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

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
                // La barre du bas est cachée si l'option est activée ET qu'on est dans une conversation
                .toolbar(tabBarHidden || bottomBarHidden ? .hidden : .visible, for: .tabBar)
                .gesture(
                    DragGesture(minimumDistance: 40)
                        .onEnded { value in
                            guard !tabBarHidden else { return }
                            if value.translation.width < -60 { selectedTab = min(selectedTab + 1, 1) }
                            if value.translation.width > 60 { selectedTab = max(selectedTab - 1, 0) }
                        }
                )

                ToastOverlay()

                if lock.locked {
                    LockScreen()
                        .transition(.opacity)
                        .zIndex(2)
                }
            }
            .preferredColorScheme(appearance.colorScheme)
            .dynamicTypeSize((TextSizeOption(rawValue: textSizeOption) ?? .system).range)
            .environmentObject(store)
            .onAppear {
                Notifier.requestPermission()
                sync.start()
                // Face ID : verrouillage au prochain lancement (pas immédiat à l'activation)
                lock.lockIfNeeded()
                Connectivity.shared.start { online in
                    guard online else { return }
                    Task { await OfflineQueue.shared.flush(store: store) }
                }
                Task {
                    await store.pull()
                    await OfflineQueue.shared.flush(store: store)
                }
            }
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .background:
                    lock.lockIfNeeded()
                case .active:
                    // Déverrouillage : Face ID demandé à chaque lancement
                    lock.lockIfNeeded()
                    Task { await OfflineQueue.shared.flush(store: store) }
                default:
                    break
                }
            }
        }
    }
}
