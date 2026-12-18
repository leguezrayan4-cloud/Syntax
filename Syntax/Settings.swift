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
        NavigationView {
            Form {
                Section {
                    ForEach(AIFont.allCases) { option in
                        Button {
                            aiFontRaw = option.rawValue
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.title)
                                        .foregroundColor(.primary)
                                    Text(option.subtitle)
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                    Text("Bonjour, je suis Syntax.")
                                        .font(option.font(size: 17))
                                        .foregroundColor(.primary)
                                        .padding(.top, 2)
                                }
                                Spacer()
                                if option == selected {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("Police des réponses de l'IA")
                } footer: {
                    Text("Ton texte reste dans la police du système. Seules les réponses de Syntax changent.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }
}
