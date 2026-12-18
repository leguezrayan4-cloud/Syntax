import SwiftUI
import UIKit

/// Style terminal de Syntax : accents jaunes, surfaces sombres (ou claires selon le thème).
/// Les couleurs s'adaptent au mode d'apparence choisi dans les réglages.
enum Term {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let background = adaptive(
        light: UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1),
        dark: UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1)
    )
    static let panel = adaptive(
        light: UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        dark: UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
    )
    static let panelElevated = adaptive(
        light: UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1),
        dark: UIColor(red: 0.11, green: 0.13, blue: 0.18, alpha: 1)
    )
    static let border = adaptive(
        light: UIColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1),
        dark: UIColor(red: 0.16, green: 0.20, blue: 0.26, alpha: 1)
    )
    static let text = adaptive(
        light: UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1),
        dark: UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1)
    )
    static let muted = adaptive(
        light: UIColor(red: 0.38, green: 0.42, blue: 0.49, alpha: 1),
        dark: UIColor(red: 0.50, green: 0.55, blue: 0.62, alpha: 1)
    )
    /// Jaune du logo : version plus foncée en mode clair pour rester lisible.
    static let accent = adaptive(
        light: UIColor(red: 0.78, green: 0.55, blue: 0.00, alpha: 1),
        dark: UIColor(red: 1.00, green: 0.84, blue: 0.04, alpha: 1)
    )
    static let accentSoft = accent.opacity(0.14)
    static let onAccent = Color.black
    static let ok = adaptive(
        light: UIColor(red: 0.10, green: 0.55, blue: 0.30, alpha: 1),
        dark: UIColor(red: 0.29, green: 0.87, blue: 0.50, alpha: 1)
    )
    static let danger = Color.red

    static func mono(_ size: CGFloat = 15) -> Font {
        .custom("JetBrainsMonoRoman-Regular", size: size)
    }
}

/// Style de bouton discret des actions sous les messages.
struct ActionChipButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Term.mono(11))
            .foregroundColor(active ? Term.accent : Term.muted)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? Term.accentSoft : Term.panel.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(active ? Term.accent.opacity(0.35) : Term.border.opacity(0.8), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// Bouton principal jaune du thème terminal.
struct AccentButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Term.mono(14))
            .foregroundColor(Term.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(enabled ? Term.accent : Term.muted.opacity(0.35))
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
    }
}
