import Foundation

enum AppConfig {
    // Adresse locale du PC hébergeant Syntax Server.
    static let serverBaseURL = "http://192.168.1.40:8787"

    // À remplacer par la clé générée dans C:\SyntaxServer\.env.
    static let serverAPIKey = "COLLE_TA_CLE_ICI"

    static let serverTimeout: TimeInterval = 180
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

    var ollamaName: String {
        return "llama3.1"
    }
}