import SwiftUI

/// Les 4 polices proposées pour les réponses de l'IA.
enum AIFont: String, CaseIterable, Identifiable {
    case nunito, robotoSlab, jetBrainsMono, eduHand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nunito: return "Nunito"
        case .robotoSlab: return "Roboto Slab"
        case .jetBrainsMono: return "JetBrains Mono"
        case .eduHand: return "Écriture manuscrite"
        }
    }

    var subtitle: String {
        switch self {
        case .nunito: return "Arrondie et douce"
        case .robotoSlab: return "À empattements, posée"
        case .jetBrainsMono: return "Monospace, technique"
        case .eduHand: return "Manuscrite, personnelle"
        }
    }

    /// Nom PostScript utilisé par SwiftUI (Font.custom).
    var postScriptName: String {
        switch self {
        case .nunito: return "Nunito-Regular"
        case .robotoSlab: return "RobotoSlab-Regular"
        case .jetBrainsMono: return "JetBrainsMonoRoman-Regular"
        case .eduHand: return "EduAUVICWANTHand-Regular"
        }
    }

    func font(size: CGFloat) -> Font {
        .custom(postScriptName, size: size)
    }
}

struct SettingsView: View {
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue
    @Environment(\.dismiss) private var dismiss

    private var selected: AIFont {
        AIFont(rawValue: aiFontRaw) ?? .nunito
    }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("$ settings")
                        .font(Term.mono(18))
                        .foregroundColor(Term.accent)
                    Spacer()
                    Button("OK") { dismiss() }
                        .font(Term.mono(16))
                        .foregroundColor(Term.accent)
                }

                Text("// police des réponses de Syntax")
                    .font(Term.mono(13))
                    .foregroundColor(Term.muted)

                VStack(spacing: 0) {
                    ForEach(AIFont.allCases) { option in
                        Button {
                            aiFontRaw = option.rawValue
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.title)
                                        .font(Term.mono(14))
                                        .foregroundColor(Term.text)
                                    Text(option.subtitle)
                                        .font(Term.mono(12))
                                        .foregroundColor(Term.muted)
                                    Text("Salut, c'est Syntax. Tu veux quoi ?")
                                        .font(option.font(size: 17))
                                        .foregroundColor(Term.text)
                                        .padding(.top, 4)
                                }
                                Spacer()
                                if option == selected {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(Term.ok)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if option != AIFont.allCases.last {
                            Rectangle().fill(Term.border).frame(height: 1)
                        }
                    }
                }
                .background(Term.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Term.border, lineWidth: 1))

                Spacer()
            }
            .padding()
        }
        .preferredColorScheme(.dark)
    }
}
