import Foundation

// Réglages fixes de l'app. Le serveur n'est pas modifiable par l'utilisateur.
enum AppConfig {
    // Adresse du serveur Ollama (ngrok ou autre), à renseigner une seule fois ici
    static let ollamaBaseURL = "https://OLLAMA-A-REMPLACER.ngrok-free.dev"
}

// Modèles proposés à l'utilisateur. Tous utilisent llama3.1 pour l'instant.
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

    // Nom réel envoyé à Ollama. À changer plus tard, quand chaque modèle sera défini.
    var ollamaName: String {
        return "llama3.1"
    }
}
