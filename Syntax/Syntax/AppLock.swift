import Foundation
import LocalAuthentication
import SwiftUI

/// Verrouillage de l'app par Face ID / code de l'iPhone. Désactivé par défaut ;
/// l'interrupteur est dans Réglages.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    @Published private(set) var locked = false
    @Published var errorText: String?

    private init() {}

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: AppSettings.faceIDKey)
    }

    /// Appelé une seule fois au lancement de l'app.
    func lockIfNeeded() {
        locked = isEnabled
    }

    func unlock() async {
        guard isEnabled else {
            locked = false
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            errorText = "Face ID ou code indisponible sur cet appareil."
            return
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Déverrouiller Syntax"
            )
            if success {
                errorText = nil
                withAnimation(.easeOut(duration: 0.2)) { locked = false }
                Haptics.play(.success)
            }
        } catch {
            errorText = "Déverrouillage annulé."
        }
    }
}

struct LockScreen: View {
    @ObservedObject var lock = AppLock.shared

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.backgroundGradient).ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.25))
                        .frame(width: 96, height: 96)
                    Image(systemName: "faceid")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(Theme.gradient)
                }

                VStack(spacing: 6) {
                    Text("Syntax est verrouillé")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Utilise Face ID pour retrouver tes conversations.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let error = lock.errorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Button {
                    Haptics.play(.navigation)
                    Task { await lock.unlock() }
                } label: {
                    Label("Déverrouiller", systemImage: "faceid")
                }
                .buttonStyle(GradientCapsuleButtonStyle())
                .frame(maxWidth: 240)
            }
            .padding(32)
        }
        .task { await lock.unlock() }
    }
}
