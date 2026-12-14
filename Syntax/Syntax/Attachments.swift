import AVFoundation
import AVKit
import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Vidéo ou document joint à un message. Le fichier est copié dans le dossier
/// « attachments » de l'app ; seul son nom est conservé dans le message.
struct AttachedFile: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case video, document
    }

    var id: String = UUID().uuidString
    let name: String
    let kind: Kind
    let storedName: String
}

enum AttachmentStore {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("attachments", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for file: AttachedFile) -> URL {
        directory.appendingPathComponent(file.storedName)
    }

    /// Copie un fichier (vidéo ou document) dans le dossier de l'app.
    static func save(from source: URL, name: String, kind: AttachedFile.Kind) -> AttachedFile? {
        let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension.lowercased()
        let stored = UUID().uuidString + "." + ext
        let target = directory.appendingPathComponent(stored)
        do {
            try FileManager.default.copyItem(at: source, to: target)
            return AttachedFile(name: name, kind: kind, storedName: stored)
        } catch {
            return nil
        }
    }
}

/// Vidéo sélectionnée dans la photothèque, copiée dans un fichier temporaire.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Élément affichable dans la liste des fichiers joints ou dans la visionneuse.
struct AttachmentEntry: Identifiable {
    enum Kind {
        case image(UIImage)
        case video(URL)
        case document(URL)
    }

    let id: String
    let name: String
    let kind: Kind
}

/// Liste de tous les fichiers joints d'une conversation.
struct AttachmentsSheet: View {
    let entries: [AttachmentEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var viewing: AttachmentEntry?

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    Text("Aucun fichier joint dans cette conversation.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    List(entries) { entry in
                        Button {
                            viewing = entry
                        } label: {
                            HStack(spacing: 12) {
                                thumbnail(entry)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).lineLimit(1)
                                    Text(kindLabel(entry))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Fichiers joints")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .fullScreenCover(item: $viewing) { entry in
                AttachmentViewer(entry: entry)
            }
        }
    }

    @ViewBuilder
    private func thumbnail(_ entry: AttachmentEntry) -> some View {
        switch entry.kind {
        case .image(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .video:
            Image(systemName: "play.rectangle.fill")
                .font(.title2)
                .foregroundStyle(Theme.gradient)
                .frame(width: 48, height: 48)
        case .document:
            Image(systemName: "doc.text.fill")
                .font(.title2)
                .foregroundStyle(Theme.gradient)
                .frame(width: 48, height: 48)
        }
    }

    private func kindLabel(_ entry: AttachmentEntry) -> String {
        switch entry.kind {
        case .image: return "Photo"
        case .video: return "Vidéo"
        case .document: return "Document"
        }
    }
}

/// Visionneuse plein écran : photo (avec zoom), vidéo ou document texte.
/// Une icône permet de partager le fichier (copier, Enregistrer, etc.).
struct AttachmentViewer: View {
    let entry: AttachmentEntry
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var documentText: String?
    @State private var showShare = false

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.ignoresSafeArea())
                .navigationTitle(entry.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showShare = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .sheet(isPresented: $showShare) {
                    ShareSheet(items: shareItems)
                }
        }
        .preferredColorScheme(.dark)
    }

    private var shareItems: [Any] {
        switch entry.kind {
        case .image(let image): return [image]
        case .video(let url), .document(let url): return [url]
        }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.kind {
        case .image(let image):
            ZoomableImage(image: image)
        case .video(let url):
            Group {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ProgressView()
                }
            }
            .onAppear {
                if player == nil {
                    player = AVPlayer(url: url)
                }
            }
            .onDisappear { player?.pause() }
        case .document(let url):
            ScrollView {
                Text(documentText ?? "Aperçu indisponible pour ce document.")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .onAppear {
                documentText = try? String(contentsOf: url, encoding: .utf8)
            }
        }
    }
}

/// Photo zoomable au pincement (de 1x à 5x).
struct ZoomableImage: View {
    let image: UIImage
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(scale)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        scale = min(max(1, lastScale * value), 5)
                    }
                    .onEnded { _ in
                        lastScale = scale
                    }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Miniature d'une vidéo (première image) avec un bouton lecture, comme pour les photos.
struct VideoThumbnailView: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(Color.white.opacity(0.08))
            }
            Image(systemName: "play.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.9))
        }
        .frame(width: 130, height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task {
            image = await Self.thumbnail(url)
        }
    }

    static func thumbnail(_ url: URL) async -> UIImage? {
        await Task.detached(priority: .utility) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            guard let cg = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
            return UIImage(cgImage: cg)
        }.value
    }
}
