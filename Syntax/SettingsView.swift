import SwiftUI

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

    /// On borne la taille dynamique au lieu de la fixer : la préférence
    /// système reste respectée à l'intérieur de la plage choisie.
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

// Réglages organisés comme les Réglages natifs d'iOS (section C). Chaque
// contrôle est branché sur une vraie valeur lue ailleurs dans l'app
// (ChatSession, Haptics, NotificationPrefs, ToastCenter, ConversationStore,
// L) : rien n'est un interrupteur décoratif.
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
    @AppStorage("darkAppearance") private var darkAppearance = true
    @AppStorage(AppSettings.customInstructionsKey) private var customInstructions = ""
    @AppStorage(AppSettings.textSizeKey) private var textSize = TextSizeOption.system.rawValue
    @AppStorage(AppSettings.faceIDKey) private var faceIDEnabled = false

    @State private var showClearConfirm = false
    @EnvironmentObject private var store: ConversationStore
    @ObservedObject private var offline = OfflineQueue.shared

    var body: some View {
        NavigationStack {
            Form {
                aiSection
                instructionsSection
                accessibilitySection
                notificationsSection
                conversationsSection
                appearanceSection
                languageSection
                aboutSection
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
    }

    private var aiSection: some View {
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
    }

    private var instructionsSection: some View {
        Section {
            TextEditor(text: $customInstructions)
                .frame(minHeight: 96)
                .textInputAutocapitalization(.sentences)
        } header: {
            Text("Instructions personnalisées")
        } footer: {
            Text("Ton, prénom, préférences de réponse… Ce texte est envoyé à l'IA au début de chaque conversation. Laisse vide pour rien ajouter.")
        }
    }

    private var accessibilitySection: some View {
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
                .onChange(of: faceIDEnabled) { enabled in
                    if enabled { Haptics.play(.importantAction) }
                }
        } header: {
            Text(t("settings.accessibility"))
        } footer: {
            Text("La taille du texte suit aussi le réglage de ton iPhone. Le verrouillage Face ID protège l'app à chaque retour en arrière-plan.")
        }
    }

    private var notificationsSection: some View {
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
        }
    }

    private var conversationsSection: some View {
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

    private var appearanceSection: some View {
        Section {
            Toggle("Mode sombre", isOn: $darkAppearance)
            Toggle(t("settings.toasts"), isOn: $toastsEnabled)
            if toastsEnabled {
                VStack(alignment: .leading) {
                    HStack {
                        Text(t("settings.toasts.duration"))
                        Spacer()
                        Text(String(format: "%.0f s", toastDuration))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $toastDuration, in: ToastCenter.minDuration...ToastCenter.maxDuration, step: 1)
                }
            }
        } header: {
            Text(t("settings.appearance"))
        }
    }

    private var languageSection: some View {
        Section {
            Picker(t("settings.language"), selection: $language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.title).tag(lang.rawValue)
                }
            }
        } header: {
            Text(t("settings.language"))
        }
    }

    private var aboutSection: some View {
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
}
