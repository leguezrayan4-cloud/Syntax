import SwiftUI

struct SettingsView: View {
    var onClose: (() -> Void)? = nil
    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue
    @AppStorage("vibrationsEnabled") private var vibrationsEnabled = true
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("notifySuccess") private var notifySuccess = true
    @AppStorage("notifyError") private var notifyError = true
    @AppStorage("hideTabBarInChat") private var hideTabBar = true
    @AppStorage("toastsEnabled") private var toastsEnabled = true
    @AppStorage("toastDuration") private var toastDuration = 2.5
    @AppStorage("toastProgress") private var toastProgress = true
    @AppStorage("animationsEnabled") private var animationsEnabled = true
    @AppStorage("appLanguage") private var language = "fr"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { aiSettings } label: { settingsRow("Intelligence artificielle", icon: "sparkles", detail: "Modèle et fonctionnement") }
                    NavigationLink { notificationSettings } label: { settingsRow("Notifications", icon: "bell.badge", detail: "Réponses et erreurs") }
                    NavigationLink { accessibilitySettings } label: { settingsRow("Accessibilité", icon: "hand.tap", detail: "Vibrations et navigation") }
                    NavigationLink { appearanceSettings } label: { settingsRow("Apparence", icon: "paintpalette", detail: "Animations et interface") }
                    NavigationLink { generalSettings } label: { settingsRow("Général", icon: "gearshape", detail: "Langue et préférences") }
                }
                Section { Text("Syntax • Version 0.1").font(.footnote).foregroundStyle(.secondary) }
            }
            .scrollContentBackground(.hidden).background(AppBackground())
            .navigationTitle("Réglages").navigationBarTitleDisplayMode(.large)
            .toolbar { if let onClose { ToolbarItem(placement: .confirmationAction) { Button("Terminé", action: onClose).tint(.orange) } } }
        }.tint(.orange)
    }

    private var aiSettings: some View {
        Form {
            Section("Modèle actif") {
                Picker("Modèle", selection: $aiModel) {
                    ForEach(AIModel.allCases) { model in Text(model.title).tag(model.rawValue) }
                }
            }
            Section { Text("Pour le moment, Syntax Free, Trust et Pro utilisent tous Llama 3.1. Leurs différences seront activées lorsque le serveur les prendra en charge.").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Intelligence artificielle").tint(.orange)
    }

    private var notificationSettings: some View {
        Form {
            Section { Toggle("Activer les notifications", isOn: $notificationsEnabled).tint(.orange) }
            Section("Recevoir une notification pour") {
                Toggle("Fin d'une réponse", isOn: $notifySuccess).disabled(!notificationsEnabled).tint(.orange)
                Toggle("Erreur ou échec", isOn: $notifyError).disabled(!notificationsEnabled).tint(.orange)
            }
            Section { Button("Autoriser les notifications sur cet appareil") { Notifier.requestPermission() }.disabled(!notificationsEnabled) }
        }.navigationTitle("Notifications").tint(.orange)
    }

    private var accessibilitySettings: some View {
        Form {
            Section("Retour haptique") {
                Toggle("Activer les vibrations", isOn: $vibrationsEnabled).tint(.orange)
                Text("Lorsqu'elles sont activées, Syntax utilise automatiquement les vibrations adaptées aux actions, réussites et erreurs.").font(.footnote).foregroundStyle(.secondary)
                Button("Tester une vibration") { Haptics.play(.success) }.disabled(!vibrationsEnabled)
            }
            Section("Navigation") { Toggle("Masquer la barre inférieure dans une conversation", isOn: $hideTabBar).tint(.orange) }
        }.navigationTitle("Accessibilité").tint(.orange)
    }

    private var appearanceSettings: some View {
        Form {
            Section("Animations") { Toggle("Activer les animations", isOn: $animationsEnabled).tint(.orange) }
            Section("Messages de confirmation") {
                Toggle("Afficher les messages", isOn: $toastsEnabled).tint(.orange)
                Toggle("Afficher la barre de progression", isOn: $toastProgress).disabled(!toastsEnabled).tint(.orange)
                VStack(alignment: .leading) {
                    HStack { Text("Durée d'affichage"); Spacer(); Text("\(toastDuration, specifier: "%.1f") s").foregroundStyle(.secondary) }
                    Slider(value: $toastDuration, in: 1...8, step: 0.5).tint(.orange).disabled(!toastsEnabled)
                }
            }
        }.navigationTitle("Apparence").tint(.orange)
    }

    private var generalSettings: some View {
        Form {
            Section("Langue de l'application") {
                Picker("Langue", selection: $language) {
                    Text("Français").tag("fr")
                    Text("English").tag("en")
                }
                Text("La langue sélectionnée s'applique aux textes de l'application compatibles. Les menus système iOS, dont certains menus de sélection et de copier-coller, suivent la langue de l'appareil.").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Général").tint(.orange)
    }

    private func settingsRow(_ title: String, icon: String, detail: String) -> some View {
        HStack(spacing: 12) { SettingsIcon(name: icon); VStack(alignment: .leading, spacing: 3) { Text(title).foregroundStyle(.primary); Text(detail).font(.caption).foregroundStyle(.secondary) } }
            .padding(.vertical, 4)
    }
}
