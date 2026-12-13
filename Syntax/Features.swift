import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Police des réponses de l'IA

/// Polices proposées pour les réponses de l'IA. Les fichiers sont embarqués
/// dans le dossier Syntax/Fonts et déclarés dans Info.plist (UIAppFonts).
enum AIFont: String, CaseIterable, Identifiable {
    case nunito, eduVIC, robotoSlab, jetBrainsMono

    static let selectedKey = "aiFont"
    static let favoritesKey = "aiFontFavorites"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nunito: return "Nunito"
        case .eduVIC: return "Edu VIC WA NT Hand"
        case .robotoSlab: return "Roboto Slab"
        case .jetBrainsMono: return "JetBrains Mono"
        }
    }

    /// Nom PostScript utilisé par SwiftUI pour charger la police.
    var postScriptName: String {
        switch self {
        case .nunito: return "Nunito-Regular"
        case .eduVIC: return "EduAUVICWANTHand-Regular"
        case .robotoSlab: return "RobotoSlab-Regular"
        case .jetBrainsMono: return "JetBrainsMonoRoman-Regular"
        }
    }

    func font(size: CGFloat) -> Font {
        Font.custom(postScriptName, size: size)
    }

    static var current: AIFont {
        AIFont(rawValue: UserDefaults.standard.string(forKey: selectedKey) ?? "") ?? .nunito
    }

    static func favoriteRawValues() -> Set<String> {
        let raw = UserDefaults.standard.string(forKey: favoritesKey) ?? ""
        return Set(raw.split(separator: ",").map(String.init))
    }

    static func setFavorite(_ font: AIFont, _ on: Bool) {
        var favorites = favoriteRawValues()
        if on { favorites.insert(font.rawValue) } else { favorites.remove(font.rawValue) }
        UserDefaults.standard.set(favorites.sorted().joined(separator: ","), forKey: favoritesKey)
    }
}

/// Liste des polices : les favorites (cœur) en haut, puis les autres.
struct AIFontPickerView: View {
    @AppStorage(AIFont.selectedKey) private var selectedRaw = AIFont.nunito.rawValue
    @AppStorage(AIFont.favoritesKey) private var favoritesRaw = ""

    private var ordered: [AIFont] {
        let favorites = Set(favoritesRaw.split(separator: ",").map(String.init))
        let fav = AIFont.allCases.filter { favorites.contains($0.rawValue) }
        let rest = AIFont.allCases.filter { !favorites.contains($0.rawValue) }
        return fav + rest
    }

    var body: some View {
        List {
            Section {
                ForEach(ordered) { font in
                    row(font)
                }
            } header: {
                Text("Police des réponses")
            } footer: {
                Text("Touche le cœur pour placer une police en haut de la liste. La police choisie s'applique aux réponses de l'IA.")
            }
        }
        .navigationTitle("Police")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ font: AIFont) -> some View {
        let isFavorite = Set(favoritesRaw.split(separator: ",").map(String.init)).contains(font.rawValue)
        return HStack(spacing: 12) {
            Button {
                selectedRaw = font.rawValue
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(font.title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Bonjour, voici une réponse d'exemple.")
                        .font(font.font(size: 17))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if selectedRaw == font.rawValue {
                Image(systemName: "checkmark")
                    .foregroundStyle(.orange)
            }

            Button {
                AIFont.setFavorite(font, !isFavorite)
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundStyle(isFavorite ? Color.red : Color.secondary)
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - Taille des boutons de saisie

enum InputSize {
    static let key = "inputSizeLevel"

    /// 0 = petite, 1 = normale, 2 = grande.
    static func scale() -> CGFloat {
        switch UserDefaults.standard.integer(forKey: key) {
        case 0: return 0.85
        case 2: return 1.2
        default: return 1
        }
    }
}

// MARK: - Présence à l'écran (notifications)

/// Conversation actuellement affichée à l'écran. Sert à ne pas notifier
/// l'utilisateur d'une réponse qu'il est en train de lire.
enum ChatPresence {
    static var openConversationID: String?
}

// MARK: - Verrou par conversation

enum ChatLock {
    /// Demande Face ID ou le code de l'iPhone. Si l'appareil n'a aucun verrou,
    /// on ne peut pas protéger la conversation : elle reste accessible.
    static func authenticate() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true
        }
        return (try? await context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "Ouvrir cette conversation verrouillée"
        )) ?? false
    }
}

// MARK: - Forme d'onde de dictée

/// Affiche le niveau sonore capté pendant la dictée (points + barres), comme
/// une piste audio qui défile de droite à gauche.
struct DictationWaveform: View {
    let levels: [CGFloat]

    var body: some View {
        Canvas { context, size in
            let count = 48
            let step = size.width / CGFloat(count)
            let midY = size.height / 2

            for i in 0..<count {
                let x = step * (CGFloat(i) + 0.5)
                let dot = Path(ellipseIn: CGRect(x: x - 1, y: midY - 1, width: 2, height: 2))
                context.fill(dot, with: .color(.gray.opacity(0.6)))
            }

            let recent = Array(levels.suffix(count))
            let offset = count - recent.count
            for (index, level) in recent.enumerated() {
                let x = step * (CGFloat(offset + index) + 0.5)
                let height = max(4, level * size.height)
                let bar = Path(roundedRect: CGRect(x: x - 1.5, y: midY - height / 2, width: 3, height: height),
                               cornerRadius: 1.5)
                context.fill(bar, with: .color(.white.opacity(0.9)))
            }
        }
        .frame(height: 28)
    }
}

// MARK: - Bibliothèque de prompts

struct SavedPrompt: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var text: String
}

@MainActor
final class PromptLibrary: ObservableObject {
    static let shared = PromptLibrary()

    @Published private(set) var prompts: [SavedPrompt] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("prompts.json")
    }()

    private init() {
        load()
    }

    func save(_ prompt: SavedPrompt) {
        if let index = prompts.firstIndex(where: { $0.id == prompt.id }) {
            prompts[index] = prompt
        } else {
            prompts.insert(prompt, at: 0)
        }
        persist()
    }

    func delete(_ id: UUID) {
        prompts.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([SavedPrompt].self, from: data) else { return }
        prompts = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(prompts) {
            try? data.write(to: fileURL)
        }
    }
}

/// Liste des prompts, avec recherche comme pour les chats. Si `onPick` est
/// fourni (depuis une conversation), toucher un prompt l'insère dans la saisie.
struct PromptsView: View {
    var onPick: ((SavedPrompt) -> Void)? = nil

    @ObservedObject private var library = PromptLibrary.shared
    @State private var query = ""
    @State private var creating = false
    @State private var editing: SavedPrompt?

    private var results: [SavedPrompt] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return library.prompts }
        return library.prompts.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.text.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        List {
            if results.isEmpty {
                Text(library.prompts.isEmpty ? "Aucun prompt. Touche + pour en créer un." : "Aucun résultat.")
                    .foregroundStyle(.secondary)
            }
            ForEach(results) { prompt in
                Button {
                    if let onPick {
                        onPick(prompt)
                    } else {
                        editing = prompt
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(prompt.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(prompt.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        library.delete(prompt.id)
                    } label: {
                        Label("Supprimer", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher un prompt")
        .navigationTitle("Prompts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    creating = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                PromptEditorView(prompt: nil)
            }
        }
        .sheet(item: $editing) { prompt in
            NavigationStack {
                PromptEditorView(prompt: prompt)
            }
        }
    }
}

struct PromptEditorView: View {
    let prompt: SavedPrompt?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField("Nom du prompt", text: $name)
            } header: {
                Text("Nom")
            }
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 160)
            } header: {
                Text("Texte")
            }
        }
        .navigationTitle(prompt == nil ? "Nouveau prompt" : "Modifier le prompt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annuler") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") {
                    PromptLibrary.shared.save(SavedPrompt(
                        id: prompt?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        text: text
                    ))
                    dismiss()
                }
                .disabled(!canSave)
            }
        }
        .onAppear {
            name = prompt?.name ?? ""
            text = prompt?.text ?? ""
        }
    }
}

/// Entrée « Prompts » dans les réglages Conversations.
struct PromptsSettingsSection: View {
    var body: some View {
        Section {
            NavigationLink(destination: PromptsView()) {
                Label("Bibliothèque de prompts", systemImage: "text.quote")
            }
        } footer: {
            Text("Enregistre les messages que tu réutilises souvent, puis insère-les dans une conversation en un tap.")
        }
    }
}

// MARK: - Sauvegarde et import

struct SyntaxBackup: Codable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var conversations: [Conversation]
    var projects: [Project]
}

/// Export et import de toutes les conversations et projets, dans les réglages.
struct BackupSettingsSection: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var shareItem: SharePayload?
    @State private var showImporter = false
    @State private var resultText: String?

    var body: some View {
        Section {
            Button {
                exportBackup()
            } label: {
                Label("Exporter toutes les conversations", systemImage: "square.and.arrow.up")
            }
            Button {
                showImporter = true
            } label: {
                Label("Importer une sauvegarde", systemImage: "square.and.arrow.down")
            }
            if let resultText {
                Text(resultText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Sauvegarde")
        } footer: {
            Text("Le fichier contient toutes tes conversations et tes projets. L'import fusionne avec l'existant : pour chaque conversation, la version la plus récente gagne.")
        }
        .sheet(item: $shareItem) { payload in
            ShareSheet(items: payload.items)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            importBackup(result)
        }
    }

    private func exportBackup() {
        let backup = SyntaxBackup(conversations: store.conversations, projects: store.projects)
        do {
            let data = try SyntaxJSON.encoder.encode(backup)
            let name = "Syntax-sauvegarde-\(Int(Date().timeIntervalSince1970)).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            shareItem = SharePayload(items: [url])
        } catch {
            ToastCenter.shared.show(.error, "Export impossible.")
        }
    }

    private func importBackup(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            resultText = "Import annulé."
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url),
              let backup = try? SyntaxJSON.decoder.decode(SyntaxBackup.self, from: data) else {
            resultText = "Fichier de sauvegarde illisible."
            return
        }
        store.mergeBackup(conversations: backup.conversations, projects: backup.projects)
        resultText = "\(backup.conversations.count) conversation(s) et \(backup.projects.count) projet(s) importés."
        ToastCenter.shared.show(.success, "Sauvegarde importée")
    }
}
