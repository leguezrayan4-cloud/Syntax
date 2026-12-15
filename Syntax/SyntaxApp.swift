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
    @ObservedObject private var account = AccountSession.shared
    @StateObject private var boot = BootLoader()
    @State private var showWelcome = !WelcomeStorage.hasSeen
    private let sync: SyncService

    var appearance: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    init() {
        Notifier.setup()
        // Listes et formulaires transparents : le dégradé de l'app reste visible derrière.
        UICollectionView.appearance().backgroundColor = .clear
        UITableView.appearance().backgroundColor = .clear
        let store = ConversationStore()
        _store = StateObject(wrappedValue: store)
        sync = SyncService(store: store)
        // Les modèles installés sur le PC apparaissent dès le lancement.
        Task { await ModelCatalog.shared.refresh() }
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Theme.backgroundGradient)
                    .ignoresSafeArea()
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

                if boot.isLoading {
                    LoadingScreenView(boot: boot)
                        .transition(.opacity)
                        .zIndex(3)
                }

                // Montré une seule fois, avant tout le reste (y compris le chargement) :
                // l'utilisateur comprend ce qu'est l'app avant de voir quoi que ce soit d'autre.
                if showWelcome {
                    WelcomeView { withAnimation { showWelcome = false } }
                        .transition(.opacity)
                        .zIndex(4)
                }
            }
            .preferredColorScheme(appearance.colorScheme)
            .modifier(TerminalTheme())
            .scrollContentBackground(.hidden)
            .animation(.easeOut(duration: 0.4), value: boot.isLoading)
            .onChange(of: account.user) { user in
                // Connexion : les données locales montent sur le compte, puis on relit le serveur.
                // Déconnexion : on vide l'appareil et on relit les données de la clé d'origine.
                Task {
                    if user != nil {
                        await store.push()
                    } else {
                        store.clearLocal()
                    }
                    await store.pull()
                }
            }
            .dynamicTypeSize((TextSizeOption(rawValue: textSizeOption) ?? .system).range)
            .environmentObject(store)
            .onAppear {
                Notifier.requestPermission()
                sync.start()
                // Face ID : le verrou ne s'applique qu'au lancement de l'app.
                lock.lockIfNeeded()
                Connectivity.shared.start { online in
                    guard online else { return }
                    Task { await OfflineQueue.shared.flush(store: store) }
                }
                Task {
                    await boot.run(store: store)
                    await OfflineQueue.shared.flush(store: store)
                }
            }
            .onChange(of: scenePhase) { phase in
                // Pas de re-verrouillage ici : sinon Face ID se redemande en boucle
                // à chaque retour au premier plan. On resynchronise seulement.
                if phase == .active {
                    Task {
                        await store.pull()
                        await OfflineQueue.shared.flush(store: store)
                    }
                }
            }
            .onChange(of: selectedTab) { tab in
                // Dans les réglages, on ne considère plus la conversation comme lue.
                if tab != 0 { ChatPresence.openConversationID = nil }
            }
        }
    }
}
