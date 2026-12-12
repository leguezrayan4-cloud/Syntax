import Foundation
import Security

// Stocke la clé API et l'adresse du serveur dans le Trousseau iOS.
// Jamais dans le code source, jamais dans UserDefaults (qui n'est pas
// chiffré), jamais dans les journaux (voir `redacted` plus bas).
enum SecureStore {
    private static let service = "com.leguezrayan.Syntax.server"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func set(_ value: String, for account: String) {
        var q = query(account)
        SecItemDelete(q as CFDictionary)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

// Accès pratique aux réglages serveur. L'adresse n'est pas secrète (elle
// reste sur le réseau local ou derrière un tunnel HTTPS) mais on la garde au
// même endroit que la clé pour centraliser la configuration réseau.
enum ServerCredentials {
    private static let urlKey = "serverBaseURL"
    private static let apiKeyKey = "serverAPIKey"

    static var baseURL: String {
        get { SecureStore.get(urlKey) ?? AppConfig.defaultServerURL }
        set { SecureStore.set(newValue, for: urlKey) }
    }

    static var apiKey: String {
        get { SecureStore.get(apiKeyKey) ?? "" }
        set { SecureStore.set(newValue, for: apiKeyKey) }
    }

    static var isConfigured: Bool { !apiKey.isEmpty }

    /// Identifiant unique et stable de cet appareil, généré une seule fois.
    /// Utilisé pour les quotas et pour ne pas se notifier soi-même en SSE.
    static var deviceID: String {
        if let existing = SecureStore.get("deviceID") { return existing }
        let fresh = UUID().uuidString
        SecureStore.set(fresh, for: "deviceID")
        return fresh
    }
}
