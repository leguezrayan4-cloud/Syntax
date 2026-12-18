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
    @ObservedObject var app: AppModel
    @AppStorage("aiFont") private var aiFontRaw = AIFont.nunito.rawValue
    @State private var faceID = Session.faceIDEnabled
    @Environment(\.dismiss) private var dismiss

    private var selected: AIFont { AIFont(rawValue: aiFontRaw) ?? .nunito }

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("$ settings").font(Term.mono(18)).foregroundColor(Term.accent)
                        Spacer()
                        Button("OK") { dismiss() }
                            .font(Term.mono(16)).foregroundColor(Term.accent)
                    }

                    section("// compte") {
                        if app.phase == .user, let me = app.me {
                            row("pseudo", me.username ?? "-")
                            row("offre", me.label)
                            row("messages restants aujourd'hui", "\(me.quota.left) / \(me.quota.daily)")
                            Button("Se déconnecter") { Task { await app.logout() } }
                                .font(Term.mono(14)).foregroundColor(.red)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            row("mode", "invité")
                            Button("Se connecter / créer un compte") { Task { await app.logout() } }
                                .font(Term.mono(14)).foregroundColor(Term.accent)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    section("// sécurité") {
                        Toggle(isOn: $faceID) {
                            Text("Verrouiller avec Face ID").font(Term.mono(14)).foregroundColor(Term.text)
                        }
                        .tint(Term.accent)
                        .padding(14)
                        .onChange(of: faceID) { Session.faceIDEnabled = $0 }
                    }

                    section("// police des réponses de Syntax") {
                        ForEach(AIFont.allCases) { option in
                            Button { aiFontRaw = option.rawValue } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(option.title).font(Term.mono(14)).foregroundColor(Term.text)
                                        Text(option.subtitle).font(Term.mono(12)).foregroundColor(Term.muted)
                                        Text("Salut, c'est Syntax. Tu veux quoi ?")
                                            .font(option.font(size: 17)).foregroundColor(Term.text).padding(.top, 4)
                                    }
                                    Spacer()
                                    if option == selected {
                                        Image(systemName: "checkmark").foregroundColor(Term.ok)
                                    }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Term.mono(13)).foregroundColor(Term.muted)
            VStack(spacing: 0) { content() }
                .background(Term.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Term.border, lineWidth: 1))
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(Term.mono(13)).foregroundColor(Term.muted)
            Spacer()
            Text(value).font(Term.mono(14)).foregroundColor(Term.text)
        }
        .padding(14)
    }
}
