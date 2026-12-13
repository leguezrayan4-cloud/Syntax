import SwiftUI

/// Chargement réel au lancement : chaque ligne correspond à une étape effectivement
/// terminée (lecture locale, serveur joignable, synchronisation, projets).
@MainActor
final class BootLoader: ObservableObject {
    @Published private(set) var lines: [String] = []
    @Published private(set) var progress: Double = 0
    @Published private(set) var isLoading = true

    /// Petite boîte partagée pour savoir si la synchronisation est terminée.
    private final class Flag {
        var done = false
    }

    func run(store: ConversationStore) async {
        await add("Conversations locales : \(store.visible.count)", progress: 0.2)

        let reachable = await Self.serverReachable()
        await add(reachable ? "Serveur joignable" : "Serveur injoignable : mode hors ligne", progress: 0.4)

        if reachable {
            let flag = Flag()
            Task {
                await store.pull()
                flag.done = true
            }
            let deadline = Date().addingTimeInterval(10)
            while !flag.done && Date() < deadline {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if flag.done {
                await add("Conversations synchronisées : \(store.visible.count)", progress: 0.7)
                await add("Projets synchronisés : \(store.projects.count)", progress: 0.85)
            } else {
                await add("Synchronisation lente : l'app continue en local", progress: 0.85)
            }
        }

        await add("Prêt", progress: 1)
        try? await Task.sleep(nanoseconds: 500_000_000)
        isLoading = false
    }

    private func add(_ line: String, progress value: Double) async {
        lines.append(line)
        withAnimation(.easeInOut(duration: 0.3)) {
            progress = value
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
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

/// Écran de chargement : « $ Syntax... » puis les étapes réelles, et une barre de progression.
struct LoadingScreenView: View {
    @ObservedObject var boot: BootLoader

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Theme.backgroundGradient)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                SyntaxTypingAnimation()

                ForEach(Array(boot.lines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 8) {
                        Text("✓")
                            .foregroundStyle(Theme.accent)
                        Text(line)
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 13, design: .monospaced))
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(Theme.gradient)
                            .frame(width: geo.size.width * boot.progress)
                    }
                }
                .frame(height: 8)
                .padding(.top, 12)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }
}
