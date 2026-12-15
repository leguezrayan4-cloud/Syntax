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

// Réglages regroupés en 4 pages (au lieu de 7 sections) :
//  • Général : modèle IA, instructions, langue, notifications
//  • Apparence : thème, police, taille du texte, haptiques et messages temporaires (accessibilité)
//  • Conversations : barre du bas, synchronisation et file d'attente, sauvegarde, prompts, projets
//  • Sécurité : Face ID global et verrou par conversation
struct SettingsView: View {
    var onClose: (() -> Void)? = nil

    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue

    var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .system }
        set { appearanceRaw = newValue.rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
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
                    NavigationLink(destination: AppearanceSettingsView()) {
                        Label("Apparence", systemImage: "paintbrush")
                    }
                    NavigationLink(destination: ConversationsSettingsView()) {
                        Label("Conversations", systemImage: "message")
                    }
                    NavigationLink(destination: SecuritySettingsView()) {
                        Label("Sécurité", systemImage: "lock.shield")
                    }
                }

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

// MARK: - Sous-pages des réglages

/// Général : modèle IA, instructions personnalisées, langue, notifications.
private struct GeneralSettingsView: View {
    @AppStorage("aiModel") private var aiModel = AIModel.free.rawValue
    @AppStorage(AppSettings.memoryScopeKey) private var memoryScope = AppSettings.memoryScopeChat
    @AppStorage(AppSettings.customInstructionsKey) private var customInstructions = ""
    @AppStorage(L.languageKey) private var language = AppLanguage.french.rawValue
    @AppStorage(NotificationPrefs.masterKey) private var notificationsEnabled = true
    @AppStorage(NotificationPrefs.replyKey) private var notifyOnReply = true
    @AppStorage(NotificationPrefs.errorKey) private var notifyOnError = true
    @State private var showProfileForm = false

    var body: some View {
        List {
            Section {
                Picker(t("settings.ai.model"), selection: $aiModel) {
                    ForEach(AIModel.allCases) { model in
                        Text(model.title).tag(model.rawValue)
                    }
                }

                Button {
                    showProfileForm = true
                } label: {
                    HStack {
                        Text("Instructions personnalisées")
                        Spacer()
                        Text(customInstructions.isEmpty ? "Non configuré" : "Configuré")
                            .foregroundStyle(customInstructions.isEmpty ? Color.secondary : Color.green)
                    }
                }
            } header: {
                Text(t("settings.ai"))
            } footer: {
                Text(t("settings.ai.footer") + " Les instructions personnalisées (prénom, nom, âge, autre) sont envoyées à l'IA à chaque message.")
            }

            Section {
                Picker("Mémoire de l'IA", selection: $memoryScope) {
                    Text("Par chat").tag(AppSettings.memoryScopeChat)
                    Text("Globale (compte)").tag(AppSettings.memoryScopeGlobal)
                }

                Picker(t("settings.language"), selection: $language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.title).tag(lang.rawValue)
                    }
                }
            } header: {
                Text(t("settings.language"))
            }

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
                Text("Pas de notification pour la conversation que tu es en train de lire.")
            }
        }
        .navigationTitle("Général")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showProfileForm) {
            CustomProfileFormView()
        }
    }
}

/// Apparence : thème, police de l'IA, taille du texte, et l'accessibilité (haptiques, messages temporaires).
private struct AppearanceSettingsView: View {
    @AppStorage(AppSettings.appearanceKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.textSizeKey) private var textSize = TextSizeOption.system.rawValue
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @AppStorage(ToastCenter.enabledKey) private var toastsEnabled = true
    @AppStorage(ToastCenter.durationKey) private var toastDuration: Double = 3

    var body: some View {
        List {
            Section {
                Picker("Mode d'apparence", selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.inline)
            } header: {
                Text("Thème")
            } footer: {
                Text("Choisis le mode clair, sombre ou suis le réglage du système.")
            }

            Section {
                NavigationLink(destination: AIFontPickerView()) {
                    Label("Police des réponses de l'IA", systemImage: "textformat")
                }
                Picker("Taille du texte", selection: $textSize) {
                    ForEach(TextSizeOption.allCases) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
            } header: {
                Text("Texte")
            } footer: {
                Text("La taille du texte suit aussi le réglage de ton iPhone.")
            }

            Section {
                Toggle(t("settings.haptics"), isOn: $hapticsEnabled)
                    .onChange(of: hapticsEnabled) { newValue in
                        if newValue { Haptics.play(.navigation) }
                    }
                Toggle("Afficher les messages temporaires", isOn: $toastsEnabled)
                if toastsEnabled {
                    Stepper("Durée des messages : \(Int(toastDuration)) s", value: $toastDuration, in: 1...10)
                }
            } header: {
                Text(t("settings.accessibility"))
            }
        }
        .navigationTitle("Apparence")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Conversations : barre du bas, synchronisation et file d'attente, sauvegarde, prompts, projets, tout effacer.
private struct ConversationsSettingsView: View {
    @AppStorage(AppSettings.bottomBarHiddenKey) private var bottomBarHidden = false
    @AppStorage(AppSettings.deleteChatsWithProjectKey) private var deleteChatsWithProject = false
    @EnvironmentObject private var store: ConversationStore
    @ObservedObject private var offline = OfflineQueue.shared
    @State private var showClearConfirm = false

    var body: some View {
        List {
            Section {
                Toggle("Afficher la barre du bas dans une conversation", isOn: Binding(
                    get: { !bottomBarHidden },
                    set: { bottomBarHidden = !$0 }
                ))
            } header: {
                Text("Affichage")
            } footer: {
                Text("Activé : la barre « Chats et Réglages » reste visible dans une conversation. Désactivé : elle disparaît.")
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
                    Label(
                        offline.isSending ? "Envoi de \(offline.count) message(s)…" : "\(offline.count) message(s) en attente",
                        systemImage: "wifi.exclamationmark"
                    )
                    .foregroundStyle(.orange)
                    Button("Réessayer maintenant") { offline.retryNow() }
                        .disabled(offline.isSending)
                    Button("Abandonner les envois en attente", role: .destructive) { offline.discardAll() }
                }
            } header: {
                Text("Synchronisation")
            } footer: {
                Text("Un message écrit sans connexion part automatiquement dès que le serveur répond, avec de nouveaux essais réguliers.")
            }

            BackupSettingsSection()
            PromptsSettingsSection()

            Section {
                Toggle("Supprimer aussi les chats quand on supprime un projet", isOn: $deleteChatsWithProject)
            } header: {
                Text("Projets")
            } footer: {
                Text("Activé : supprimer un projet supprime aussi ses conversations. Désactivé : elles sont gardées dans la liste principale.")
            }

            Section {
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
            }
        }
        .navigationTitle("Conversations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Sécurité : Face ID pour toute l'app, et verrou par conversation.
private struct SecuritySettingsView: View {
    @AppStorage(AppSettings.faceIDKey) private var faceIDEnabled = false
    @EnvironmentObject private var store: ConversationStore

    private var lockedCount: Int {
        store.visible.filter { $0.locked }.count
    }

    var body: some View {
        List {
            Section {
                Toggle("Verrouiller l'app avec Face ID", isOn: Binding(
                    get: { faceIDEnabled },
                    set: { wanted in
                        // On confirme avec Face ID (ou le code) avant de changer le réglage.
                        FaceIDAuth.authenticate(reason: wanted ? "Activer le verrouillage de Syntax" : "Désactiver le verrouillage de Syntax") { ok in
                            if ok { faceIDEnabled = wanted }
                        }
                    }
                ))
            } header: {
                Text("Toute l'app")
            } footer: {
                Text("Face ID (ou le code de l'iPhone) est demandé à chaque lancement de l'app.")
            }

            Section {
                HStack {
                    Text("Conversations verrouillées")
                    Spacer()
                    Text("\(lockedCount)").foregroundStyle(.secondary)
                }
            } header: {
                Text("Par conversation")
            } footer: {
                Text("Pour verrouiller une conversation, fais un appui long dessus dans la liste puis choisis « Verrouiller la conversation ». Elle demande alors Face ID à chaque ouverture, son aperçu est masqué et la recherche n'en lit pas le contenu. Pour enlever un verrou, Face ID est demandé.")
            }
        }
        .navigationTitle("Sécurité")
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
