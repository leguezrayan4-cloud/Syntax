import SwiftUI

/// Chargement réel au lancement. Les étapes (lecture locale, serveur, synchronisation,
/// projets) s'exécutent bien, mais elles restent invisibles : l'utilisateur ne voit
/// que l'animation « Syntax... » façon terminal.
@MainActor
final class BootLoader: ObservableObject {
    @Published private(set) var isLoading = true

    /// Petite boîte partagée pour savoir si la synchronisation est terminée.
    private final class Flag {
        var done = false
    }

    /// Durée minimale d'affichage : le temps que « Syntax... » s'écrive en entier.
    private static let minimumDisplay: TimeInterval = 1.2

    func run(store: ConversationStore) async {
        let started = Date()

        if await Self.serverReachable() {
            let flag = Flag()
            Task {
                await store.pull()
                flag.done = true
            }
            let deadline = Date().addingTimeInterval(10)
            while !flag.done && Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }

        let remaining = Self.minimumDisplay - Date().timeIntervalSince(started)
        if remaining > 0 {
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
        }
        isLoading = false
    }

    private static func serverReachable() async -> Bool {
        guard let url = URL(string: ServerCredentials.baseURL + "/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
        guard let result = try? await URLSession.shared.data(for: req),
              let http = result.1 as? HTTPURLResponse else { return false }
        return http.statusCode == 200
    }
}

/// Écran de chargement : uniquement « $ Syntax... » façon terminal, sans étapes ni barre.
struct LoadingScreenView: View {
    @ObservedObject var boot: BootLoader

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Theme.backgroundGradient)
                .ignoresSafeArea()

            SyntaxTypingAnimation(size: 20, loop: true)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}
