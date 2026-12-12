import UIKit

// Types de vibrations proposés dans les réglages
enum VibrationStyle: String, CaseIterable, Identifiable {
    case off, light, medium, heavy, success, warning, error, rhythm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Aucune"
        case .light: return "Légère"
        case .medium: return "Moyenne"
        case .heavy: return "Forte"
        case .success: return "Succès"
        case .warning: return "Avertissement"
        case .error: return "Erreur"
        case .rhythm: return "Rythmée"
        }
    }
}

enum Haptics {
    // Vibration choisie dans les réglages, utilisée quand une réponse arrive
    static var chosen: VibrationStyle {
        VibrationStyle(rawValue: UserDefaults.standard.string(forKey: "vibrationStyle") ?? "light") ?? .light
    }

    // Joue le style demandé, ou celui des réglages si aucun n'est donné
    static func play(_ style: VibrationStyle? = nil) {
        let s = style ?? chosen
        switch s {
        case .off:
            return
        case .light:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .medium:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .heavy:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .rhythm:
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.prepare()
            generator.impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { generator.impactOccurred() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { generator.impactOccurred() }
        }
    }
}
