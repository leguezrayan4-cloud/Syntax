import SwiftUI

/// Modèle installé sur le PC, tel que le serveur le décrit.
struct InstalledModel: Decodable, Identifiable, Equatable {
    let name: String
    let vision: Bool
    let thinking: Bool?
    let tools: Bool?
    var id: String { name }
}

private struct ModelsResponse: Decodable {
    let models: [InstalledModel]
    let defaultModel: String?
    let visionModel: String?
}

/// Choix de l'utilisateur. Vide = modèle par défaut du serveur.
enum ChosenModel {
    static let key = "chosenOllamaModel"

    static var current: String? {
        let value = UserDefaults.standard.string(forKey: key) ?? ""
        return value.isEmpty ? nil : value
    }
}

/// Liste des modèles installés, lue sur Syntax Server (qui interroge Ollama).
@MainActor
final class ModelCatalog: ObservableObject {
    static let shared = ModelCatalog()

    @Published private(set) var models: [InstalledModel] = []
    @Published private(set) var defaultModel: String?
    @Published private(set) var reachable = true

    func refresh() async {
        let client = SyntaxServerClient(
            baseURL: ServerCredentials.baseURL,
            apiKey: ServerCredentials.apiKey,
            deviceID: ServerCredentials.deviceID,
            modelTier: .free
        )
        do {
            let req = try client.request(path: "/api/models", method: "GET")
            let data = try await client.send(req)
            let decoded = try SyntaxJSON.decoder.decode(ModelsResponse.self, from: data)
            models = decoded.models
            defaultModel = decoded.defaultModel
            reachable = true
        } catch {
            // Serveur ou Ollama injoignable : on garde la dernière liste connue.
            reachable = false
        }
    }
}

/// Panneau du bouton modèle : modèles installés en haut, niveaux Syntax en bas.
struct ModelPickerSheet: View {
    let needsVision: Bool
    @Binding var chosen: String
    @Binding var tierRaw: String
    @ObservedObject private var catalog = ModelCatalog.shared
    @Environment(\.dismiss) private var dismiss

    private var visibleModels: [InstalledModel] {
        needsVision ? catalog.models.filter(\.vision) : catalog.models
    }

    private var effectiveChoice: String? {
        chosen.isEmpty ? catalog.defaultModel : chosen
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if needsVision {
                        Text("Images ou vidéos jointes : seuls les modèles de vision sont proposés.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if visibleModels.isEmpty {
                        Text(catalog.reachable
                             ? "Aucun modèle compatible installé."
                             : "Impossible de joindre le PC. Vérifie qu'il est allumé.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleModels) { model in
                        Button {
                            chosen = model.name
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.name)
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 8) {
                                        if model.vision {
                                            Label("Vision", systemImage: "eye")
                                        }
                                        if model.thinking == true {
                                            Label("Réflexion", systemImage: "brain")
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if effectiveChoice == model.name {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Modèles installés")
                }

                Section {
                    ForEach(AIModel.allCases) { tier in
                        Button {
                            tierRaw = tier.rawValue
                        } label: {
                            HStack {
                                Text(tier.title)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if tierRaw == tier.rawValue {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Niveau Syntax")
                }
            }
            .navigationTitle("Modèle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("OK") { dismiss() }
                }
            }
            .task { await catalog.refresh() }
        }
    }
}
