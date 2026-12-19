import SwiftUI

/// Écran de démarrage : un terminal qui affiche les étapes de chargement (animation seulement).
struct LoadingScreen: View {
    private let cmd = "$ syntax --start"
    private let lines = [
        "› vérification de la session ............ ok",
        "› chargement des polices ................ ok",
        "› connexion au serveur .................. ok",
        "› préparation de l'interface ............ ok",
    ]

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            TimelineView(.animation) { context in
                LoadingFrame(time: context.date.timeIntervalSinceReferenceDate, cmd: cmd, lines: lines)
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Une image de l'animation : les lignes apparaissent une à une, le curseur clignote.
struct LoadingFrame: View {
    let time: Double
    let cmd: String
    let lines: [String]

    private var visibleCount: Int {
        min(lines.count, Int(time.truncatingRemainder(dividingBy: 6.0) / 0.45))
    }

    private var cursorOn: Bool {
        Int(time * 2) % 2 == 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cmd)
                .font(Term.mono(14))
                .foregroundColor(Term.accent)
            ForEach(0..<visibleCount, id: \.self) { i in
                Text(lines[i])
                    .font(Term.mono(12))
                    .foregroundColor(Term.muted)
            }
            HStack(spacing: 6) {
                Text("$").font(Term.mono(14)).foregroundColor(Term.accent)
                Rectangle()
                    .fill(Term.accent)
                    .frame(width: 8, height: 14)
                    .opacity(cursorOn ? 1 : 0)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
