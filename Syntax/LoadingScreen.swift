import SwiftUI

/// Écran de démarrage : un terminal qui affiche les étapes de chargement (animation seulement).
struct LoadingScreen: View {
    private let steps: [(cmd: String, lines: [String])] = [
        ("$ syntax --start", [
            "› vérification de la session ............ ok",
            "› chargement des polices ................ ok",
            "› connexion au serveur .................. ok",
            "› préparation de l'interface ............ ok",
        ]),
    ]

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let started = Date.timeIntervalSinceReferenceDate
                _ = started
                let step = 0.45
                let elapsed = t.truncatingRemainder(dividingBy: 6.0)
                let visible = min(steps[0].lines.count, Int(elapsed / step))
                let cursorOn = Int(t * 2) % 2 == 0
                VStack(alignment: .leading, spacing: 8) {
                    Text(steps[0].cmd)
                        .font(Term.mono(14))
                        .foregroundColor(Term.accent)
                    ForEach(0..<visible, id: \.self) { i in
                        Text(steps[0].lines[i])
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
        .preferredColorScheme(.dark)
    }
}
