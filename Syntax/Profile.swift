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
    @State private var showLogoutConfirm = false
    @State private var cropImage: UIImage?

    private var displayName: String {
        session.user?.name ?? session.user?.username ?? ""
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    AvatarView(avatar: session.user?.avatar, name: displayName, size: 96)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }

                Section {
                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Label("Importer un logo", systemImage: "photo")
                    }
                    if let avatar = session.user?.avatar, !avatar.isEmpty {
                        Button(role: .destructive) {
                            Task { await resetAvatar() }
                        } label: {
                            Label("Revenir au logo de base", systemImage: "arrow.uturn.backward")
                        }
                    }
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
                        showLogoutConfirm = true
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
            .confirmationDialog("Se déconnecter de Syntax ?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("Se déconnecter", role: .destructive) {
                    Task {
                        await session.logout()
                        dismiss()
                    }
                }
                Button("Annuler", role: .cancel) {}
            }
            .sheet(isPresented: Binding(get: { cropImage != nil }, set: { if !$0 { cropImage = nil } })) {
                if let image = cropImage {
                    AvatarCropView(image: image) { url in
                        Task { await upload(url) }
                    }
                }
            }
        }
    }

    private func importPicked(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            errorText = "Cette image ne peut pas être utilisée."
            pickedItem = nil
            return
        }
        pickedItem = nil
        cropImage = image
    }

    private func upload(_ url: String) async {
        do {
            try await session.setAvatar(url)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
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

/// Recadrage du logo : aperçu rond, zoom et déplacement. La flèche valide, avec ou sans modification.
struct AvatarCropView: View {
    let image: UIImage
    let onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    private let frameSide: CGFloat = 280

    private var total: CGFloat { max(1, zoom * pinch) }
    private var shown: CGSize {
        CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: frameSide, height: frameSide)
                        .scaleEffect(total)
                        .offset(shown)
                        .frame(width: frameSide, height: frameSide)
                        .clipShape(Circle())
                        .contentShape(Circle())
                        .gesture(
                            DragGesture()
                                .updating($drag) { value, state, _ in state = value.translation }
                                .onEnded { value in
                                    pan = CGSize(width: pan.width + value.translation.width,
                                                 height: pan.height + value.translation.height)
                                }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .updating($pinch) { value, state, _ in state = value }
                                .onEnded { value in zoom = min(max(1, zoom * value), 5) }
                        )
                    Circle()
                        .stroke(Color.white.opacity(0.7), lineWidth: 2)
                        .frame(width: frameSide, height: frameSide)
                        .allowsHitTesting(false)
                }
                Text("Déplace et zoome pour cadrer ton logo. Tu peux valider sans rien changer.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Cadrer le logo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        onDone(cropped())
                        dismiss()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                }
            }
        }
    }

    /// Découpe le carré visible et le réduit à 256 px, en JPEG.
    private func cropped() -> String {
        let w = image.size.width
        let h = image.size.height
        let base = min(w, h)
        let side = base / total
        let k = frameSide / base
        var cx = w / 2 - shown.width / (k * total)
        var cy = h / 2 - shown.height / (k * total)
        cx = min(max(cx, side / 2), w - side / 2)
        cy = min(max(cy, side / 2), h - side / 2)
        let out: CGFloat = 256
        let s2 = out / side
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: out, height: out))
        let result = renderer.image { _ in
            image.draw(in: CGRect(x: -(cx - side / 2) * s2, y: -(cy - side / 2) * s2,
                                  width: w * s2, height: h * s2))
        }
        guard let jpeg = result.jpegData(compressionQuality: 0.8) else { return "" }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }
}
