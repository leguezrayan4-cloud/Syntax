import Foundation

enum AppConfig {
    static let serverTimeout: TimeInterval = 180

    /// Configuration figée dans le binaire : l'utilisateur ne peut ni voir ni
    /// modifier l'adresse ni la clé. Le domaine ngrok est réservé au compte et
    /// ne change donc jamais d'un lancement à l'autre.
    static let serverURL = "https://slider-crazed-latch.ngrok-free.dev"
    static let apiKey = "813494479c38ebb86a524b9649e80e357237331521e57b15d1ceaa42662d067b"

    /// En-tête demandé par ngrok gratuit pour éviter la page d'avertissement.
    static let ngrokSkipWarning = "true"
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

    /// Modèles utilisés côté serveur : le texte (outils) et la vision (photos).
    /// Le serveur impose de toute façon son propre modèle : ce champ sert
    /// uniquement d'indication locale / d'en-tête X-Syntax-Model.
    var ollamaName: String { "syntax-llama" }
    static let visionModelName = "syntax-llama-vision"

    var headerValue: String { rawValue }
}
