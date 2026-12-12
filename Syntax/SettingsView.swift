import SwiftUI

// Paramètres : onglet en bas, ou plein écran depuis une conversation (avec « Terminé »)
struct SettingsView: View {
    var onClose: (() -> Void)? = nil

    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue
    @AppStorage("vibrationStyle") private var vibrationStyle = VibrationStyle.light.rawValue
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Modèle", selection: $aiModel) {
                        ForEach(AIModel.allCases) { model in
                            Text(model.title).tag(model.rawValue)
                        }
                    }
                } header: {
                    Text("Intelligence")
                } footer: {
                    Text("Syntax Free est gratuit. Trust et Pro seront définis plus tard.")
                }

                Section {
                    Picker("Type de vibration", selection: $vibrationStyle) {
                        ForEach(VibrationStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                    Button("Essayer") {
                        Haptics.play(VibrationStyle(rawValue: vibrationStyle) ?? .light)
                    }
                } header: {
                    Text("Vibrations")
                }

                Section {
                    Toggle("Notification à la fin d'une réponse", isOn: $notificationsEnabled)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Une notification arrive aussi quand une réponse échoue.")
                }
            }
            .navigationTitle("Paramètres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Terminé", action: onClose)
                    }
                }
            }
        }
    }
}
