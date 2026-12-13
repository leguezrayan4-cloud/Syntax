import SwiftUI

// Écran d'accueil (section K) : montré une seule fois, au tout premier
// lancement, avant même l'écran de chargement. Explique ce qu'est Syntax et
// comment l'app fonctionne (modèle local via Ollama, serveur maison, hors
// ligne, projets). Purement informatif : aucune donnée n'est créée ici.
struct WelcomePage: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let text: String
}

enum WelcomeStorage {
    static let hasSeenKey = "hasSeenWelcome"

    static var hasSeen: Bool {
        get { UserDefaults.standard.bool(forKey: hasSeenKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasSeenKey) }
    }
}

struct WelcomeView: View {
    var onFinish: () -> Void

    @State private var index = 0

    private var pages: [WelcomePage] {
        L.current == .french ? Self.frenchPages : Self.englishPages
    }

    private static let frenchPages: [WelcomePage] = [
        WelcomePage(
            icon: "terminal",
            title: "Bienvenue sur Syntax",
            text: "Syntax est un assistant conversationnel qui tourne sur ton propre ordinateur, pas sur un serveur distant inconnu. Tes conversations restent chez toi."
        ),
        WelcomePage(
            icon: "desktopcomputer",
            title: "Ton PC fait le travail",
            text: "L'app se connecte à Syntax Server, installé sur ton ordinateur, qui fait tourner le modèle d'IA (Ollama) et répond à tes messages. Garde-le lancé pour discuter."
        ),
        WelcomePage(
            icon: "wrench.and.screwdriver",
            title: "Des outils en plus",
            text: "Calculs, météo, conversions, recherche web… Syntax peut utiliser des outils pour te donner des réponses vérifiées plutôt que devinées."
        ),
        WelcomePage(
            icon: "antenna.radiowaves.left.and.right",
            title: "Même hors ligne",
            text: "Pas de réseau ? Tes messages sont mis en attente et envoyés automatiquement dès que la connexion revient. Rien n'est perdu."
        ),
        WelcomePage(
            icon: "person.2",
            title: "Projets et partage",
            text: "Organise tes discussions par projet et partage-les avec d'autres comptes si besoin. On peut commencer !"
        )
    ]

    private static let englishPages: [WelcomePage] = [
        WelcomePage(
            icon: "terminal",
            title: "Welcome to Syntax",
            text: "Syntax is a chat assistant that runs on your own computer, not on some unknown remote server. Your conversations stay with you."
        ),
        WelcomePage(
            icon: "desktopcomputer",
            title: "Your computer does the work",
            text: "The app connects to Syntax Server, installed on your computer, which runs the AI model (Ollama) and answers your messages. Keep it running to chat."
        ),
        WelcomePage(
            icon: "wrench.and.screwdriver",
            title: "Extra tools",
            text: "Calculations, weather, conversions, web search… Syntax can use tools to give you verified answers instead of guesses."
        ),
        WelcomePage(
            icon: "antenna.radiowaves.left.and.right",
            title: "Works offline too",
            text: "No connection? Your messages are queued and sent automatically once you're back online. Nothing is lost."
        ),
        WelcomePage(
            icon: "person.2",
            title: "Projects and sharing",
            text: "Organize your chats into projects and share them with other accounts if needed. Let's get started!"
        )
    ]

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.backgroundGradient).ignoresSafeArea()

            VStack(spacing: 0) {
                TabView(selection: $index) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { i, page in
                        pageView(page).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button(action: advance) {
                    Text(index == pages.count - 1
                         ? (L.current == .french ? "Commencer" : "Get started")
                         : (L.current == .french ? "Suivant" : "Next"))
                }
                .buttonStyle(GradientCapsuleButtonStyle())
                .padding(.horizontal, 24)

                if index < pages.count - 1 {
                    Button(L.current == .french ? "Passer" : "Skip") {
                        finish()
                    }
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 14)
                } else {
                    Color.clear.frame(height: 14 + 13) // conserve la hauteur du bouton "Passer"
                }
            }
            .padding(.bottom, 24)
        }
        .animation(.easeOut(duration: 0.25), value: index)
    }

    private func pageView(_ page: WelcomePage) -> some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().fill(Theme.gradient).frame(width: 96, height: 96).opacity(0.9)
                Image(systemName: page.icon)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(page.title)
                .font(.title2.bold())
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(page.text)
                .font(.body)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
    }

    private func advance() {
        if index < pages.count - 1 {
            index += 1
        } else {
            finish()
        }
    }

    private func finish() {
        WelcomeStorage.hasSeen = true
        onFinish()
    }
}
