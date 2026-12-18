import SwiftUI

/// Tutoriel de premier lancement (revu depuis les réglages).
struct TutorialView: View {
    let onDone: () -> Void
    @State private var page = 0

    private let pages: [(icon: String, title: String, text: String)] = [
        ("sparkles", "Bienvenue sur Syntax",
         "Une IA qui tourne sur ton propre serveur. Pose une question, dicte-la, ou touche une suggestion pour commencer."),
        ("sidebar.left", "Chats et projets",
         "Le panneau de gauche liste tes chats. Un appui long permet de renommer, épingler ou ranger une conversation dans un projet."),
        ("brain", "Réflexion et outils",
         "Quand Syntax réfléchit, la réflexion apparaît en ligne : tu peux la dérouler. Il peut aussi calculer, convertir et chercher sur le web."),
        ("arrow.triangle.2.circlepath", "Arrêter et reprendre",
         "Le bouton carré arrête une réponse. Si tu fermes l'app, la réponse continue sur le serveur et revient à la réouverture."),
        ("mic.fill", "Raccourcis et tâches",
         "Dis « Nouvelle conversation avec Syntax » à Siri. Dans les réglages, tu peux programmer des questions qui tournent toutes seules."),
    ]

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 20) {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        VStack(spacing: 16) {
                            if i == 0 {
                                Image("SyntaxLogo")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 96, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            } else {
                                Image(systemName: pages[i].icon)
                                    .font(.system(size: 44))
                                    .foregroundColor(Term.accent)
                            }
                            Text(pages[i].title)
                                .font(Term.mono(18))
                                .foregroundColor(Term.text)
                            Text(pages[i].text)
                                .font(Term.mono(13))
                                .foregroundColor(Term.muted)
                                .multilineTextAlignment(.center)
                        }
                        .padding(28)
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))

                HStack {
                    Button("Passer") { onDone() }
                        .font(Term.mono(14))
                        .foregroundColor(Term.muted)
                    Spacer()
                    Button {
                        if page < pages.count - 1 { page += 1 } else { onDone() }
                    } label: {
                        Text(page == pages.count - 1 ? "C'est parti" : "Suivant")
                            .font(Term.mono(15))
                            .foregroundColor(Term.onAccent)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 11)
                            .background(Term.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        }
        .preferredColorScheme(.dark)
    }
}
