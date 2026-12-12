import UIKit

enum HapticKind { case light, success, warning, error }
enum Haptics {
    static func play(_ kind: HapticKind = .light) {
        guard Prefs.vibrations else { return }
        switch kind {
        case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
