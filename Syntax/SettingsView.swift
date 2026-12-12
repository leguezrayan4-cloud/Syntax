import SwiftUI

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

    @State private var serverURL: String = ServerCredentials.baseURL
    @State private var apiKey: String = ServerCredentials.apiKey
    @State private var showClearConfirm = false
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        NavigationStack {
            Form {
                aiSection
                accessibilitySection
                notificationsSection
                conversationsSection
                appearanceSection
                languageSection
                serverSection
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

    private var accessibilitySection: some View {
        Section {
            Toggle(t("settings.haptics"), isOn: $hapticsEnabled)
                .onChange(of: hapticsEnabled) { _, newValue in
                    if newValue { Haptics.play(.navigation) }
                }
        } header: {
            Text(t("settings.accessibility"))
        } footer: {
            Text(t("settings.haptics.footer"))
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle(t("settings.notifications.master"), isOn: $notificationsEnabled)
                .onChange(of: notificationsEnabled) { _, enabled in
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
                } else if ServerCredentials.isConfigured {
                    Label("OK", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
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

    private var serverSection: some View {
        Section {
            TextField("http://192.168.1.40:8787", text: $serverURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onChange(of: serverURL) { _, newValue in
                    ServerCredentials.baseURL = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            SecureField(t("settings.server.key"), text: $apiKey)
                .onChange(of: apiKey) { _, newValue in
                    ServerCredentials.apiKey = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                }
        } header: {
            Text(t("settings.server"))
        } footer: {
            Text(t("settings.server.footer"))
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
