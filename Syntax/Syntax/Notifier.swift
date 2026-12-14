import Foundation
import UserNotifications

// Affiche les bannières même quand l'app est ouverte
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

enum Notifier {
    static let delegate = NotificationDelegate()

    static func setup() {
        UNUserNotificationCenter.current().delegate = delegate
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(200))
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Préférences de notifications RÉELLEMENT appliquées (section E du cahier
/// des charges) : un interrupteur général, un pour les réponses terminées
/// normalement, un pour les erreurs. Chaque appel vérifie les deux niveaux
/// avant d'envoyer quoi que ce soit.
enum NotificationKind { case reply, error }

enum NotificationPrefs {
    static let masterKey = "notificationsEnabled"
    static let replyKey = "notifyOnReply"
    static let errorKey = "notifyOnError"

    private static func flag(_ key: String, default def: Bool) -> Bool {
        (UserDefaults.standard.object(forKey: key) as? Bool) ?? def
    }

    static var masterEnabled: Bool { flag(masterKey, default: true) }
    static var replyEnabled: Bool { flag(replyKey, default: true) }
    static var errorEnabled: Bool { flag(errorKey, default: true) }

    static func notifyIfEnabled(kind: NotificationKind, title: String, body: String) {
        guard masterEnabled else { return }
        switch kind {
        case .reply: guard replyEnabled else { return }
        case .error: guard errorEnabled else { return }
        }
        Notifier.send(title: title, body: body)
    }
}
