import SwiftUI

struct SettingsView: View {
    @AppStorage("ollamaModel") private var model = AppConfig.defaultModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Modèle", selection: $model) {
                        ForEach(AppConfig.models, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                } header: {
                    Text("Intelligence")
                } footer: {
                    Text("Le modèle doit savoir utiliser des outils.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                }
            }
        }
    }
}
