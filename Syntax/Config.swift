import Foundation

enum AppConfig {
    static let serverTimeout: TimeInterval = 180

    /// Clé UserDefaults/Keychain partagées. La clé API et l'adresse du
    /// serveur ne sont JAMAIS codées en dur dans le binaire : l'utilisateur
    /// les saisit dans Réglages > Serveur, et elles sont conservées dans le
    /// Trousseau iOS (Keychain), jamais journalisées.
    static let defaultServerURL = "http://192.168.1.40:8787"
}

enum AIModel: String, CaseIterable, Identifiable {
    case free, trust, pro

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: return "Syntax Free"
        case .trust: return "Syntax Trust"
        case .pro: return "Syntax Pro"
        }
    }

    /// Les trois offres utilisent le même modèle Ollama pour le moment.
    /// Le serveur impose de toute façon ce modèle côté back-end : ce champ
    /// sert uniquement d'indication locale / d'en-tête X-Syntax-Model.
    var ollamaName: String { "llama3.1" }

    var headerValue: String { rawValue }
}
