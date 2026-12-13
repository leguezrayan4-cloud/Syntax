import Foundation

/// Configuration réseau figée. L'adresse et la clé sont compilées dans l'app :
/// il n'existe plus aucun écran permettant de les voir ou de les modifier.
/// Le domaine ngrok est réservé au compte, il ne change jamais.
enum ServerCredentials {
    static var baseURL: String { AppConfig.serverURL }
    static var apiKey: String { AppConfig.apiKey }
    static var isConfigured: Bool { true }

    private static let deviceKey = "syntax.deviceID"

    /// Identifiant unique et stable de cet appareil, généré une seule fois.
    /// Utilisé pour les quotas et pour ne pas se notifier soi-même en SSE.
    static var deviceID: String {
        if let existing = UserDefaults.standard.string(forKey: deviceKey), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: deviceKey)
        return fresh
    }
}
