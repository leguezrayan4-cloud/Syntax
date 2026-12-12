import Foundation

// Réglages fixes de l'app. Le serveur n'est pas modifiable par l'utilisateur.
enum AppConfig {
    // Adresse du serveur Ollama (ngrok ou autre), à renseigner une seule fois ici
    static let ollamaBaseURL = "https://OLLAMA-A-REMPLACER.ngrok-free.dev"

    static let models = ["llama3.1", "qwen2.5", "mistral-nemo"]
    static let defaultModel = "llama3.1"
}
