import SwiftUI

/// État global : connexion, invité, verrouillage Face ID.
@MainActor
final class AppModel: ObservableObject {
    enum Phase { case loading, signedOut, guest, user }

    @Published var phase: Phase = .loading
    @Published var me: MeInfo?
    @Published var locked = false
    @Published var authError: String?

    func bootstrap() async {
        if Session.token == nil {
            phase = .signedOut
        } else {
            await refreshMe()
        }
    }

    func refreshMe() async {
        do {
            let info = try await API.send(MeInfo.self, "GET", "api/me")
            me = info
            phase = info.kind == "user" ? .user : .guest
        } catch {
            Session.token = nil
            me = nil
            phase = .signedOut
            authError = "Session expirée, reconnecte-toi."
        }
    }

    func auth(username: String, password: String, register: Bool) async {
        authError = nil
        do {
            let path = register ? "api/auth/register" : "api/auth/login"
            let reply = try await API.send(AuthReply.self, "POST", path,
                                           body: ["username": username, "password": password])
            Session.token = reply.token
            await refreshMe()
        } catch {
            authError = error.localizedDescription
        }
    }

    func continueAsGuest() async {
        authError = nil
        await refreshMe()
    }

    func logout() async {
        _ = try? await API.send(OKReply.self, "POST", "api/auth/logout")
        Session.token = nil
        me = nil
        phase = .signedOut
    }

    func lockIfNeeded() {
        if Session.faceIDEnabled { locked = true }
    }

    func unlock() async {
        if await BiometricLock.unlock() { locked = false }
    }
}

@main
struct SyntaxApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @ObservedObject var app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            switch app.phase {
            case .loading:
                ProgressView().tint(Term.accent)
            case .signedOut:
                AuthView(app: app)
            case .guest, .user:
                MainView(app: app)
            }
            if app.locked {
                LockView(app: app)
            }
        }
        .task { await app.bootstrap() }
        .onChange(of: scenePhase) { phase in
            if phase == .background { app.lockIfNeeded() }
            if phase == .active && app.locked { Task { await app.unlock() } }
        }
    }
}

struct LockView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        ZStack {
            Term.background.ignoresSafeArea()
            VStack(spacing: 20) {
                Text("$ syntax --locked")
                    .font(Term.mono(18))
                    .foregroundColor(Term.accent)
                Button {
                    Task { await app.unlock() }
                } label: {
                    Text("Déverrouiller")
                        .font(Term.mono(15))
                        .foregroundColor(Term.background)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(Term.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .task { await app.unlock() }
    }
}
