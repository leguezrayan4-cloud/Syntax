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
    var username: String? = nil
    var avatar: String? = nil
}

struct SessionInfo: Decodable, Identifiable {
    let createdAt: Double?
    let expires: Double
    let current: Bool
    var id: String { "\(createdAt ?? 0)-\(expires)" }
}

/// Connexion et gestion du compte Syntax.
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

    /// Requête publique (inscription, connexion).
    private func publicPost(_ path: String, _ body: [String: String]) async throws -> Data {
        guard let url = URL(string: ServerCredentials.baseURL + path) else { throw SyntaxServerError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = AppConfig.serverTimeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
        req.httpBody = try JSONEncoder().encode(body)
        return try await perform(req)
    }

    /// Requête authentifiée avec le jeton du compte. Les valeurs vont dans le corps JSON.
    private func authed(_ method: String, _ path: String, _ body: [String: String]? = nil) async throws -> Data {
        guard let token = AccountKeychain.token,
              let url = URL(string: ServerCredentials.baseURL + path) else {
            throw SyntaxServerError.unauthorized
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = AppConfig.serverTimeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(AppConfig.ngrokSkipWarning, forHTTPHeaderField: "ngrok-skip-browser-warning")
        if let body { req.httpBody = try JSONEncoder().encode(body) }
        return try await perform(req)
    }

    private func perform(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw SyntaxServerError.server(status, message ?? "Erreur inconnue.")
        }
        return data
    }

    private func adopt(_ user: AccountUser, token: String? = nil) {
        if let token { AccountKeychain.store(token) }
        self.user = user
        UserDefaults.standard.set(try? JSONEncoder().encode(user), forKey: Self.userKey)
        errorText = nil
    }

    /// Logo du compte (data URL), ou nil pour revenir au logo de base.
    func setAvatar(_ dataURL: String?) async throws {
        let data = try await authed("POST", "/api/me/avatar", ["avatar": dataURL ?? ""])
        let updated = try JSONDecoder().decode(AccountUser.self, from: data)
        adopt(updated)
    }

    /// Création de compte par identifiant et mot de passe.
    func createAccount(username: String, password: String) async {
        busy = true
        defer { busy = false }
        do {
            let response = try JSONDecoder().decode(AuthResponse.self, from: try await publicPost("/api/auth/register", [
                "username": username, "password": password
            ]))
            adopt(response.user, token: response.token)
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Connexion par identifiant et mot de passe.
    func signIn(username: String, password: String) async {
        busy = true
        defer { busy = false }
        do {
            let response = try JSONDecoder().decode(AuthResponse.self, from: try await publicPost("/api/auth/login", [
                "username": username, "password": password
            ]))
            adopt(response.user, token: response.token)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func register(name: String, email: String, password: String) async {
        busy = true
        defer { busy = false }
        do {
            let response = try JSONDecoder().decode(AuthResponse.self, from: try await publicPost("/api/auth/register", [
                "name": name, "email": email, "password": password
            ]))
            adopt(response.user, token: response.token)
        } catch {
            errorText = error.localizedDescription
        }
    }

    func login(email: String, password: String) async {
        busy = true
        defer { busy = false }
        do {
            let response = try JSONDecoder().decode(AuthResponse.self, from: try await publicPost("/api/auth/login", [
                "email": email, "password": password
            ]))
            adopt(response.user, token: response.token)
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Révoque le jeton côté serveur (si possible) puis efface les données locales du compte.
    func logout() async {
        _ = try? await authed("POST", "/api/auth/logout")
        clearLocal()
    }

    private func clearLocal() {
        AccountKeychain.store(nil)
        UserDefaults.standard.removeObject(forKey: Self.userKey)
        user = nil
    }

    // MARK: - Gestion du compte

    func updateName(_ name: String) async throws {
        let data = try await authed("PATCH", "/api/me", ["name": name])
        adopt(try JSONDecoder().decode(AccountUser.self, from: data))
    }

    func changeEmail(email: String, password: String) async throws {
        let data = try await authed("POST", "/api/me/email", ["email": email, "password": password])
        adopt(try JSONDecoder().decode(AccountUser.self, from: data))
    }

    /// Change le mot de passe ; tous les autres appareils sont déconnectés côté serveur.
    func changePassword(current: String, new: String) async throws {
        _ = try await authed("POST", "/api/me/password", ["currentPassword": current, "newPassword": new])
    }

    func sessions() async throws -> [SessionInfo] {
        let data = try await authed("GET", "/api/me/sessions")
        return try JSONDecoder().decode([SessionInfo].self, from: data)
    }

    func revokeOtherSessions() async throws {
        _ = try await authed("POST", "/api/me/sessions/revoke-others")
    }

    /// Supprime définitivement le compte après confirmation du mot de passe.
    func deleteAccount(password: String) async throws {
        _ = try await authed("DELETE", "/api/me", ["password": password])
        clearLocal()
    }
}

/// Réglages > Compte : profil, sécurité et connexion.
struct AccountSettingsView: View {
    @ObservedObject private var session = AccountSession.shared
    @State private var mode = 0
    @State private var username = ""
    @State private var password = ""

    private var handle: String {
        username.trimmingCharacters(in: .whitespaces).lowercased()
    }

    private var canSubmit: Bool {
        if mode == 1 {
            return handle.count >= 3 && password.count >= 8
        }
        return !handle.isEmpty && !password.isEmpty
    }

    var body: some View {
        List {
            if let user = session.user, session.isSignedIn {
                Section {
                    LabeledContent("Identifiant", value: user.username ?? user.name)
                } header: {
                    Text("Profil")
                }

                Section {
                    NavigationLink(destination: ChangeNameView()) {
                        Label("Modifier le pseudo", systemImage: "person.text.rectangle")
                    }
                    NavigationLink(destination: ChangePasswordView()) {
                        Label("Modifier le mot de passe", systemImage: "key")
                    }
                } header: {
                    Text("Modifier")
                }

                Section {
                    NavigationLink(destination: SessionsView()) {
                        Label("Appareils connectés", systemImage: "iphone.and.ipad")
                    }
                    Button(role: .destructive) {
                        Task { await session.logout() }
                    } label: {
                        Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } header: {
                    Text("Sécurité")
                }

                Section {
                    NavigationLink(destination: DeleteAccountView()) {
                        Label("Supprimer le compte", systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("La suppression efface tes conversations personnelles et tes liens publics. Un compte qui possède un projet doit d'abord supprimer ou transférer ce projet.")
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
                    TextField("Identifiant", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe (8 caractères minimum)", text: $password)
                } footer: {
                    if mode == 1 {
                        Text("Identifiant : 3 à 24 caractères, lettres, chiffres, _ . -")
                    }
                }

                Section {
                    Button {
                        Task {
                            if mode == 1 {
                                await session.createAccount(username: handle, password: password)
                            } else {
                                await session.signIn(username: handle, password: password)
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

private struct AccountFormError: View {
    let text: String?
    var body: some View {
        if let text {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }
}

struct ChangeNameView: View {
    @ObservedObject private var session = AccountSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                TextField("Pseudo", text: $name)
                    .onAppear { name = session.user?.name ?? "" }
            } footer: {
                Text("Le pseudo est affiché à tes collaborateurs dans les projets partagés.")
            }
            Section {
                Button("Enregistrer") {
                    Task {
                        saving = true
                        defer { saving = false }
                        do {
                            try await session.updateName(name.trimmingCharacters(in: .whitespacesAndNewlines))
                            ToastCenter.shared.show(.success, "Pseudo modifié")
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                AccountFormError(text: error)
            }
        }
        .navigationTitle("Pseudo")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ChangeEmailView: View {
    @ObservedObject private var session = AccountSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                TextField("Nouvelle adresse e-mail", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Mot de passe actuel", text: $password)
            } footer: {
                Text("Pour changer d'adresse, confirme ton mot de passe actuel.")
            }
            Section {
                Button("Enregistrer") {
                    Task {
                        saving = true
                        defer { saving = false }
                        do {
                            try await session.changeEmail(email: email.trimmingCharacters(in: .whitespaces), password: password)
                            ToastCenter.shared.show(.success, "E-mail modifié")
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .disabled(!email.contains("@") || password.isEmpty || saving)
                AccountFormError(text: error)
            }
        }
        .navigationTitle("E-mail")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { email = session.user?.email ?? "" }
    }
}

struct ChangePasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var error: String?
    @State private var saving = false

    private var valid: Bool {
        !current.isEmpty && new.count >= 8 && new == confirm && new != current
    }

    var body: some View {
        Form {
            Section {
                SecureField("Mot de passe actuel", text: $current)
                SecureField("Nouveau mot de passe", text: $new)
                SecureField("Confirmer le nouveau mot de passe", text: $confirm)
            } footer: {
                Text("8 caractères minimum. Tous tes autres appareils seront déconnectés.")
            }
            if !new.isEmpty && new.count < 8 {
                Text("Le nouveau mot de passe est trop court.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if !confirm.isEmpty && new != confirm {
                Text("Les deux mots de passe ne correspondent pas.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Section {
                Button("Changer le mot de passe") {
                    Task {
                        saving = true
                        defer { saving = false }
                        do {
                            try await AccountSession.shared.changePassword(current: current, new: new)
                            ToastCenter.shared.show(.success, "Mot de passe modifié")
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .disabled(!valid || saving)
                AccountFormError(text: error)
            }
        }
        .navigationTitle("Mot de passe")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SessionsView: View {
    @State private var sessions: [SessionInfo] = []
    @State private var error: String?
    @State private var confirmRevoke = false

    var body: some View {
        List {
            Section {
                ForEach(sessions) { info in
                    HStack {
                        Label(info.current ? "Cet appareil" : "Autre appareil",
                              systemImage: info.current ? "iphone" : "ipad")
                        Spacer()
                        if let created = info.createdAt {
                            Text(Date(timeIntervalSince1970: created / 1000), style: .date)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Chaque connexion reste valable 30 jours.")
            }
            Section {
                Button(role: .destructive) {
                    confirmRevoke = true
                } label: {
                    Label("Déconnecter les autres appareils", systemImage: "xmark.circle")
                }
                AccountFormError(text: error)
            }
        }
        .navigationTitle("Appareils")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .confirmationDialog("Déconnecter tous les autres appareils ?", isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("Déconnecter", role: .destructive) {
                Task {
                    do {
                        try await AccountSession.shared.revokeOtherSessions()
                        await reload()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    private func reload() async {
        do {
            sessions = try await AccountSession.shared.sessions()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct DeleteAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmFinal = false
    @State private var error: String?
    @State private var deleting = false

    var body: some View {
        Form {
            Section {
                SecureField("Mot de passe", text: $password)
            } footer: {
                Text("Cette action est définitive : conversations personnelles, liens publics et connexion seront supprimés.")
            }
            Section {
                Button(role: .destructive) {
                    confirmFinal = true
                } label: {
                    HStack {
                        if deleting { ProgressView() }
                        Text("Supprimer définitivement mon compte")
                    }
                }
                .disabled(password.isEmpty || deleting)
                AccountFormError(text: error)
            }
        }
        .navigationTitle("Supprimer le compte")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Dernière confirmation", isPresented: $confirmFinal, titleVisibility: .visible) {
            Button("Supprimer mon compte", role: .destructive) {
                Task {
                    deleting = true
                    defer { deleting = false }
                    do {
                        try await AccountSession.shared.deleteAccount(password: password)
                        ToastCenter.shared.show(.info, "Compte supprimé")
                        dismiss()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Il n'y a pas de retour possible.")
        }
    }
}
