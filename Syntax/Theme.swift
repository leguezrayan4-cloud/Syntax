import SwiftUI

// Identité visuelle unique de l'app (section A) : un dégradé orange cohérent
// partout, réutilisé par le bouton d'envoi, le sélecteur de modèle, le
// bouton "+ Nouveau" et les autres actions importantes.
enum Theme {
    static let gradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.62, blue: 0.0), Color(red: 1.0, green: 0.38, blue: 0.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let background = Color(red: 0.07, green: 0.07, blue: 0.09)
    /// Arrière-plan de l'app : le dégradé orange, assombri vers le bas.
    static let backgroundGradient = LinearGradient(
        colors: [
            Color(red: 0.11, green: 0.11, blue: 0.12),
            Color(red: 0.08, green: 0.08, blue: 0.09),
            Color(red: 0.05, green: 0.05, blue: 0.06)
        ],
        startPoint: .top, endPoint: .bottom
    )
    static let card = Color.white.opacity(0.06)
    /// Version unie du dégradé, pour les fonds translucides (iOS 16 compatible).
    static let accent = Color(red: 1.0, green: 0.45, blue: 0.0)
}

struct GradientCapsuleButtonStyle: ButtonStyle {
    var isEnabled: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background {
                if isEnabled {
                    Capsule().fill(Theme.gradient)
                } else {
                    Capsule().fill(Color.gray.opacity(0.3))
                }
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Style terminal de toute l'app : toutes les polices système passent en chasse fixe
/// (iOS 16.1 et plus). Les polices personnalisées (réponses de l'IA) ne sont pas touchées.
struct TerminalTheme: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.1, *) {
            content.fontDesign(.monospaced)
        } else {
            content
        }
    }
}
