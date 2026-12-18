import Foundation
import Security
import LocalAuthentication

enum Session {
    static var token: String? {
        get { Keychain.read("authToken") }
        set {
            if let v = newValue { Keychain.save(v, "authToken") } else { Keychain.delete("authToken") }
        }
    }

    /// Identifiant d'appareil pour le mode invité (dossier séparé sur le serveur).
    static var guestID: String {
        if let g = UserDefaults.standard.string(forKey: "guestID") { return g }
        let g = UUID().uuidString.lowercased()
        UserDefaults.standard.set(g, forKey: "guestID")
        return g
    }

    static var faceIDEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "faceIDLock") }
        set { UserDefaults.standard.set(newValue, forKey: "faceIDLock") }
    }
}

enum Keychain {
    private static let service = "com.leguezrayan.syntax"

    static func save(_ value: String, _ key: String) {
        delete(key)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(q as CFDictionary)
    }
}

enum BiometricLock {
    /// Demande Face ID (ou le code de l'iPhone en repli). Sans code configuré, on ne bloque pas.
    static func unlock() async -> Bool {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return await withCheckedContinuation { cont in
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Déverrouille Syntax") { ok, _ in
                cont.resume(returning: ok)
            }
        }
    }
}
