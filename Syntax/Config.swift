import Foundation

enum Config {
    // Adresse publique du serveur (ngrok) et clé : doivent correspondre au .env du serveur.
    static let serverURL = URL(string: "https://slider-crazed-latch.ngrok-free.dev")!
    static let apiKey = "REMPLACE_MOI_PAR_LA_MEME_CLE_QUE_LE_SERVEUR"
}
