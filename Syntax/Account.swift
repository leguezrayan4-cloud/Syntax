import Foundation
import Security
import SwiftUI

/// Jeton de compte stocké dans le trousseau iOS (jamais dans UserDefaults).
enum AccountKeychain {
    private static let service = "com.leguezrayan.Syntax.account"

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token"
        ]
    }

    static var token: String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func store(_ token: String?) {
        SecItemDelete(baseQuery() as CFDictionary)
        guard let token, let data = token.data(using: .utf8) else { return }
        var query = baseQuery()
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }
}

struct AccountUser: Codable, Equatable {
    let id: String
    let name: String
    let email: String
}

/// Connexion au compte Syntax : inscription (avec code), connexion, déconnexion.
@MainActor
final class AccountSession: ObservableObject {
    static let shared = AccountSession()

    private static let userKey = "syntax.accountUser"

    @Published private(set) var user: AccountUser?
    @Published var errorText: String?
    @Published var busy = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.userKey),
           let cached = try? JSONDecoder().decode(AccountUser.self, from: data) {
            user = cached
        }
    }

    var isSignedIn: Bool { AccountKeychain.token != nil }

    private struct AuthResponse: Decodable {
        let token: String
        let user: AccountUser
    }

    private func post(_ path: String, _ body: [String: String]) async throws -> AuthResponse {
        guard let url = URL(string: ServerCredentials.baseURL + path) else { throw SyntaxServerError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = AppConfig.serverTimeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
        req.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw SyntaxServerError.server(status, message ?? "Erreur inconnue.")
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    private func adopt(_ response: AuthResponse) {
        AccountKeychain.store(response.token)
        user = response.user
        UserDefaults.standard.set(try? JSONEncoder().encode(response.user), forKey: Self.userKey)
        errorText = nil
    }

    func register(name: String, email: String, password: String, signupCode: String) async {
        busy = true
        defer { busy = false }
        do {
            adopt(try await post("/api/auth/register", [
                "name": name, "email": email, "password": password, "signupCode": signupCode
            ]))
        } catch {
            errorText = error.localizedDescription
        }
    }

    func login(email: String, password: String) async {
        busy = true
        defer { busy = false }
        do {
            adopt(try await post("/api/auth/login", ["email": email, "password": password]))
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Révoque le jeton côté serveur (si possible) puis efface les données locales du compte.
    func logout() async {
        if let token = AccountKeychain.token,
           let url = URL(string: ServerCredentials.baseURL + "/api/auth/logout") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
            _ = try? await URLSession.shared.data(for: req)
        }
        AccountKeychain.store(nil)
        UserDefaults.standard.removeObject(forKey: Self.userKey)
        user = nil
    }
}

/// Réglages > Compte : connexion, inscription, déconnexion.
struct AccountSettingsView: View {
    @ObservedObject private var session = AccountSession.shared
    @State private var mode = 0
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var signupCode = ""

    private var canSubmit: Bool {
        let emailOK = email.contains("@")
        let passwordOK = password.count >= 8
        if mode == 1 {
            return emailOK && passwordOK && !name.trimmingCharacters(in: .whitespaces).isEmpty
                && !signupCode.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return emailOK && !password.isEmpty
    }

    var body: some View {
        List {
            if let user = session.user, session.isSignedIn {
                Section {
                    LabeledContent("Nom", value: user.name)
                    LabeledContent("E-mail", value: user.email)
                    Button(role: .destructive) {
                        Task { await session.logout() }
                    } label: {
                        Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } header: {
                    Text("Compte")
                } footer: {
                    Text("Tes projets partagés et tes liens sont liés à ce compte.")
                }
            } else {
                Section {
                    Picker("Action", selection: $mode) {
                        Text("Se connecter").tag(0)
                        Text("Créer un compte").tag(1)
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    if mode == 1 {
                        TextField("Nom affiché", text: $name)
                    }
                    TextField("E-mail", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe (8 caractères minimum)", text: $password)
                    if mode == 1 {
                        SecureField("Code d'inscription", text: $signupCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } footer: {
                    if mode == 1 {
                        Text("L'inscription demande le code donné par la personne qui gère le serveur.")
                    }
                }

                Section {
                    Button {
                        Task {
                            if mode == 1 {
                                await session.register(name: name, email: email, password: password, signupCode: signupCode)
                            } else {
                                await session.login(email: email, password: password)
                            }
                        }
                    } label: {
                        HStack {
                            if session.busy { ProgressView() }
                            Text(mode == 1 ? "Créer le compte" : "Se connecter")
                        }
                    }
                    .disabled(!canSubmit || session.busy)

                    if let error = session.errorText {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .navigationTitle("Compte")
        .navigationBarTitleDisplayMode(.inline)
    }
}
