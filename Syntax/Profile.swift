import SwiftUI
import PhotosUI
import UIKit

/// Logo du compte : l'image importée, ou l'initiale sur fond coloré (logo de base).
struct AvatarView: View {
    let avatar: String?
    let name: String
    var size: CGFloat = 34

    var body: some View {
        Group {
            if let image = AvatarView.image(from: avatar) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.25))
                    Text(String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .bold))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    static func image(from dataURL: String?) -> UIImage? {
        guard let dataURL, !dataURL.isEmpty, let comma = dataURL.firstIndex(of: ",") else { return nil }
        let base64 = String(dataURL[dataURL.index(after: comma)...])
        guard let data = Data(base64Encoded: base64) else { return nil }
        return UIImage(data: data)
    }

    /// Réduit l'image (256 px) et la convertit en JPEG, pour rester léger.
    static func dataURL(from image: UIImage) -> String? {
        let longest = max(image.size.width, image.size.height)
        let ratio = longest > 0 ? min(256 / longest, 1) : 1
        let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: target)
        let small = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = small.jpegData(compressionQuality: 0.7) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }
}

/// Écran Profil : logo, identifiant, pseudo, mot de passe, réglages, appareils, déconnexion.
struct ProfileView: View {
    @ObservedObject private var session = AccountSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickedItem: PhotosPickerItem?
    @State private var errorText: String?

    private var displayName: String {
        session.user?.name ?? session.user?.username ?? ""
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 12) {
                        AvatarView(avatar: session.user?.avatar, name: displayName, size: 96)
                        PhotosPicker(selection: $pickedItem, matching: .images) {
                            Label("Changer le logo", systemImage: "photo")
                        }
                        if let avatar = session.user?.avatar, !avatar.isEmpty {
                            Button(role: .destructive) {
                                Task { await resetAvatar() }
                            } label: {
                                Text("Revenir au logo de base")
                                    .font(.footnote)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                Section("Compte") {
                    LabeledContent("Identifiant", value: session.user?.username ?? "—")
                    NavigationLink {
                        ChangeNameView()
                    } label: {
                        LabeledContent("Pseudo", value: displayName)
                    }
                    NavigationLink {
                        ChangePasswordView()
                    } label: {
                        Label("Modifier le mot de passe", systemImage: "key")
                    }
                }

                Section("Application") {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Réglages", systemImage: "gearshape")
                    }
                    NavigationLink {
                        SessionsView()
                    } label: {
                        Label("Appareils connectés", systemImage: "iphone.and.ipad")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await session.logout()
                            dismiss()
                        }
                    } label: {
                        Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Profil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("OK") { dismiss() }
                }
            }
            .onChange(of: pickedItem) { item in
                Task { await importPicked(item) }
            }
        }
    }

    private func importPicked(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let url = AvatarView.dataURL(from: image) else {
            errorText = "Cette image ne peut pas être utilisée."
            return
        }
        do {
            try await session.setAvatar(url)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        pickedItem = nil
    }

    private func resetAvatar() async {
        do {
            try await session.setAvatar(nil)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
