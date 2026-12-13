import SwiftUI
import LocalAuthentication

enum TextSizeOption: String, CaseIterable, Identifiable {
    case system, small, normal, large, xlarge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Système"
        case .small: return "Petit"
        case .normal: return "Normal"
        case .large: return "Grand"
        case .xlarge: return "Très grand"
        }
    }

    var range: ClosedRange<DynamicTypeSize> {
        switch self {
        case .system: return .xSmall ... .accessibility5
        case .small: return .xSmall ... .medium
        case .normal: return .small ... .large
        case .large: return .large ... .xxLarge
        case .xlarge: return .xLarge ... .accessibility5
        }
    }
}

/// Mode d'apparence de l'app.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case light = "Clair"
    case dark = "Sombre"
    case system = "Système"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

// Réglages organisés comme les Réglages natifs d'iOS (section C).
// Chaque section principale ouvre une sous-page avec les réglages eux-mêmes.
struct SettingsView: View {
    var onClose: (() -> Void)? = nil

    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(NotificationPrefs.masterKey) private var notificationsEnabled = true
    @AppStorage(NotificationPrefs.replyKey) private var notifyOnReply = true
    @AppStorage(NotificationPrefs.errorKey) private var notifyOnError = true
    @AppStorage(ToastCenter.enabledKey) private var toastsEnabled = true
    @AppStorage(ToastCenter.durationKey) private var toastDuration: Double = 3
    @AppStorage(L.languageKey) private var language = AppLanguage.french.rawValue
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.customInstructionsKey) private var customInstructions = ""
    @AppStorage(AppSettings.textSizeKey) private var textSize = TextSizeOption.system.rawValue
    @AppStorage(AppSettings.faceIDKey) private var faceIDEnabled = false
    @AppStorage(AppSettings.bottomBarHiddenKey) private var bottomBarHidden = false

    var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .system }
        set { appearanceRaw = newValue.rawValue }
    }

    @State private var showClearConfirm = false
    @State private var showProfileForm = false
    @EnvironmentObject private var store: ConversationStore
    @ObservedObject private var offline = OfflineQueue.shared

    var body: some View {
        NavigationStack {
            List {
                // Général
                Section {
                    NavigationLink(destination: AccountSettingsView()) {
                        Label("Compte et connexion", systemImage: "person.crop.circle")
                    }
                } footer: {
                    Text("Connecte-toi pour retrouver tes projets partagés et tes liens.")
                }

                Section {
                    NavigationLink(destination: GeneralSettingsView()) {
                        Label("Général", systemImage: "gear")
                    }
                } header: {
                    Text("Général")
                }

                // Accessibilité
                Section {
                    NavigationLink(destination: AccessibilitySettingsView()) {
                        Label("Accessibilité", systemImage: "person.circle")
                    }
                } header: {
                    Text("Accessibilité")
                }

                // Apparence
                Section {
                    NavigationLink(destination: AppearanceSettingsView()) {
                        Label("Apparence", systemImage: "paintbrush")
                    }
                } header: {
                    Text("Apparence")
                }

                // Notifications
                Section {
                    NavigationLink(destination: NotificationsSettingsView()) {
                        Label("Notifications", systemImage: "bell")
                    }
                } header: {
                    Text("Notifications")
                }

                // Conversations
                Section {
                    NavigationLink(destination: ConversationsSettingsView()) {
                        Label("Conversations", systemImage: "message")
                    }
                } header: {
                    Text("Conversations")
                }

                // Langue
                Section {
                    Picker(t("settings.language"), selection: $language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.title).tag(lang.rawValue)
                        }
                    }
                } header: {
                    Text(t("settings.language"))
                }

                // À propos
                Section {
                    HStack {
                        Text(t("settings.about"))
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(t("settings.other"))
                }
            }
            .navigationTitle(t("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t("list.done"), action: onClose)
                    }
                }
            }
        }
        .preferredColorScheme(appearance.colorScheme)
    }
}

// MARK: - Sous-pannes des réglages

/// Général : modèle IA, instructions personnalisées (questionnaire), synchronisation, effacer tout.
private struct GeneralSettingsView: View {
    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue
    @AppStorage(AppSettings.customInstructionsKey) private var customInstructions = ""
    @State private var showProfileForm = false
    @State private var showClearConfirm = false
    @EnvironmentObject private var store: ConversationStore
    @ObservedObject private var offline = OfflineQueue.shared

    var body: some View {
        List {
            Section {
                Picker(t("settings.ai.model"), selection: $aiModel) {
                    ForEach(AIModel.allCases) { model in
                        Text(model.title).tag(model.rawValue)
                    }
                }
            } header: {
                Text(t("settings.ai"))
            } footer: {
                Text(t("settings.ai.footer"))
            }

            Section {
                Button {
                    showProfileForm = true
                } label: {
                    HStack {
                        Text("Instructions personnalisées")
                        Spacer()
                        if customInstructions.isEmpty {
                            Text("Non configuré")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Configuré")
                                .foregroundStyle(.green)
                        }
                    }
                }
            } header: {
                Text("Instructions personnalisées")
            } footer: {
                Text("Répondez au questionnaire pour définir votre profil (prénom, nom, âge, autre). Ces informations sont envoyées à l'IA à chaque message.")
            }

            Section {
                HStack {
                    Text(t("settings.conversations.sync"))
                    Spacer()
                    if store.isSyncing {
                        ProgressView()
                    } else if let error = store.lastSyncError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(2)
                    } else {
                        Label("OK", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                if offline.count > 0 {
                    Label("\(offline.count) message(s) en attente", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Text(t("settings.conversations.clear"))
                }
                .confirmationDialog(t("settings.conversations.clear"), isPresented: $showClearConfirm, titleVisibility: .visible) {
                    Button(t("common.delete"), role: .destructive) {
                        store.delete(Set(store.visible.map(\.id)))
                        Haptics.play(.importantAction)
                        ToastCenter.shared.show(.info, t("toast.deleted.plural"))
                    }
                    Button(t("common.cancel"), role: .cancel) {}
                }
            } header: {
                Text(t("settings.conversations"))
            }
        }
        .navigationTitle("Général")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showProfileForm) {
            CustomProfileFormView()
        }
    }
}

/// Accessibilité : haptiques, taille du texte, Face ID.
private struct AccessibilitySettingsView: View {
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(AppSettings.textSizeKey) private var textSize = TextSizeOption.system.rawValue
    @AppStorage(AppSettings.faceIDKey) private var faceIDEnabled = false
    @AppStorage(InputSize.key) private var inputSizeLevel = 1
    @AppStorage(ToastCenter.enabledKey) private var toastsEnabled = true
    @AppStorage(ToastCenter.durationKey) private var toastDuration: Double = 3

    var body: some View {
        List {
            Section {
                Toggle(t("settings.haptics"), isOn: $hapticsEnabled)
                    .onChange(of: hapticsEnabled) { newValue in
                        if newValue { Haptics.play(.navigation) }
                    }

                Picker("Taille du texte", selection: $textSize) {
                    ForEach(TextSizeOption.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }

                Toggle("Verrouiller avec Face ID", isOn: $faceIDEnabled)

                Toggle("Afficher les messages temporaires", isOn: $toastsEnabled)
                Stepper("Durée des messages : \(Int(toastDuration)) s", value: $toastDuration, in: 1...10)

                Picker("Taille des boutons de saisie", selection: $inputSizeLevel) {
                    Text("Petite").tag(0)
                    Text("Normale").tag(1)
                    Text("Grande").tag(2)
                }
            } header: {
                Text(t("settings.accessibility"))
            } footer: {
                Text("La taille du texte suit aussi le réglage de ton iPhone. Le verrouillage Face ID se déclenche à chaque lancement de l'app.")
            }
        }
        .navigationTitle("Accessibilité")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Apparence : sélection Clair / Sombre / Système (pas une case à cocher).
private struct AppearanceSettingsView: View {
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue

    var body: some View {
        List {
            Section {
                Picker("Mode d'apparence", selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.inline)

                NavigationLink(destination: AIFontPickerView()) {
                    Label("Police des réponses de l'IA", systemImage: "textformat")
                }

                // Paramètre pour afficher/masquer la barre du bas dans une conversation
                Toggle("Masquer la barre du bas dans les conversations", isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: AppSettings.bottomBarHiddenKey) },
                    set: { UserDefaults.standard.set($0, forKey: AppSettings.bottomBarHiddenKey) }
                ))
            } header: {
                Text("Apparence")
            } footer: {
                Text("Choisissez le mode clair, sombre ou suivez le réglage du système. Vous pouvez aussi masquer la barre du bas quand vous êtes dans une conversation.")
            }
        }
        .navigationTitle("Apparence")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Notifications : autoriser les notifications, réponses terminées, erreurs.
private struct NotificationsSettingsView: View {
    @AppStorage(NotificationPrefs.masterKey) private var notificationsEnabled = true
    @AppStorage(NotificationPrefs.replyKey) private var notifyOnReply = true
    @AppStorage(NotificationPrefs.errorKey) private var notifyOnError = true

    var body: some View {
        List {
            Section {
                Toggle(t("settings.notifications.master"), isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { enabled in
                        if enabled { Notifier.requestPermission() }
                    }
                Toggle(t("settings.notifications.reply"), isOn: $notifyOnReply)
                    .disabled(!notificationsEnabled)
                Toggle(t("settings.notifications.error"), isOn: $notifyOnError)
                    .disabled(!notificationsEnabled)
            } header: {
                Text(t("settings.notifications"))
            } footer: {
                Text("Quand une notification arrive, l'app vérifie si vous êtes dans la conversation concernée. Si vous êtes dans les réglages, la notification est quand même envoyée.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Conversations : paramètre de la barre du bas, effacer tout.
private struct ConversationsSettingsView: View {
    @AppStorage(AppSettings.bottomBarHiddenKey) private var bottomBarHidden = false
    @AppStorage(AppSettings.deleteChatsWithProjectKey) private var deleteChatsWithProject = false

    var body: some View {
        List {
            Section {
                Toggle("Afficher la barre du bas dans une conversation", isOn: Binding(
                    get: { !bottomBarHidden },
                    set: { bottomBarHidden = !$0 }
                ))
            } header: {
                Text("Barre du bas")
            } footer: {
                Text("Quand cette option est activée, la barre 'Chat et Réglages' reste visible dans une conversation. Sinon, elle disparaît.")
            }
            BackupSettingsSection()
            PromptsSettingsSection()
            Section {
                Toggle("Supprimer aussi les chats quand on supprime un projet", isOn: $deleteChatsWithProject)
            } header: {
                Text("Projets")
            } footer: {
                Text("Activé : supprimer un projet supprime aussi ses conversations. Désactivé : les conversations sont gardées dans la liste principale.")
            }
        }
        .navigationTitle("Conversations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Formulaire de questionnaire pour les instructions personnalisées.
struct CustomProfileFormView: View {
    @AppStorage(AppSettings.customInstructionsKey) private var customInstructions = ""
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var age = ""
    @State private var other = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Prénom", text: $firstName)
                    TextField("Nom", text: $lastName)
                    TextField("Âge", text: $age)
                        .keyboardType(.numberPad)
                } header: {
                    Text("Votre profil")
                }

                Section {
                    TextEditor(text: $other)
                        .frame(minHeight: 100)
                } header: {
                    Text("Autre")
                } footer: {
                    Text("Écrivez ce que vous voulez que l'IA sache sur vous.")
                }

                Section {
                    Button {
                        var parts: [String] = []
                        if !firstName.isEmpty { parts.append("Prénom : \(firstName)") }
                        if !lastName.isEmpty { parts.append("Nom : \(lastName)") }
                        if !age.isEmpty { parts.append("Âge : \(age)") }
                        if !other.isEmpty { parts.append("Autre : \(other)") }
                        customInstructions = parts.joined(separator: " | ")
                        dismiss()
                    } label: {
                        Text("Enregistrer")
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(.white)
                            .padding()
                            .background(Theme.gradient)
                            .clipShape(Capsule())
                    }
                    .disabled(firstName.isEmpty && lastName.isEmpty && age.isEmpty && other.isEmpty)
                }
            }
            .navigationTitle("Instructions personnalisées")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
            .onAppear {
                // Pré-remplir depuis les instructions existantes
                if !customInstructions.isEmpty {
                    other = customInstructions
                }
            }
        }
    }
}

/// Face ID : authentification pour confirmer l'activation du verrouillage.
enum FaceIDAuth {
    static func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            completion(false)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }
}
