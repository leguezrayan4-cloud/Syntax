import SwiftUI

@main
struct SyntaxApp: App {
    @StateObject private var store: ConversationStore
    @State private var tabBarHidden = false
    @State private var selectedTab = 0
    @AppStorage("darkAppearance") private var darkAppearance = true
    @AppStorage(AppSettings.textSizeKey) private var textSizeOption = TextSizeOption.system.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var lock = AppLock.shared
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
                .toolbar(tabBarHidden ? .hidden : .visible, for: .tabBar)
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
            .preferredColorScheme(darkAppearance ? .dark : .light)
            .dynamicTypeSize((TextSizeOption(rawValue: textSizeOption) ?? .system).range)
            .environmentObject(store)
            .onAppear {
                Notifier.requestPermission()
                sync.start()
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
                    Task { await OfflineQueue.shared.flush(store: store) }
                default:
                    break
                }
            }
        }
    }
}
