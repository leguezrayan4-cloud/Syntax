import SwiftUI

// Localisation légère, appliquée globalement (section J). Le réglage de
// langue est stocké une fois et lu par la fonction `t(_:)` utilisée dans
// toute l'app : réglages, menus, toasts, notifications, messages d'erreur.
// Limite assumée : ce mécanisme couvre les textes de l'interface qui
// passent par `t(_:)` ; il ne remplace pas un vrai catalogue
// Localizable.strings exhaustif (qui demanderait de ré-écrire chaque
// chaîne existante du projet).
enum AppLanguage: String, CaseIterable, Identifiable {
    case french = "fr"
    case english = "en"

    var id: String { rawValue }
    var title: String { self == .french ? "Français" : "English" }
}

enum L {
    static let languageKey = "appLanguage"

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: languageKey) ?? "") ?? .french
    }

    private static let table: [String: [AppLanguage: String]] = [
        "settings.title": [.french: "Réglages", .english: "Settings"],
        "settings.ai": [.french: "Intelligence artificielle", .english: "Artificial intelligence"],
        "settings.ai.model": [.french: "Modèle", .english: "Model"],
        "settings.ai.footer": [.french: "Syntax Free, Trust et Pro utilisent le même modèle pour le moment.", .english: "Syntax Free, Trust and Pro currently use the same model."],
        "settings.accessibility": [.french: "Accessibilité", .english: "Accessibility"],
        "settings.haptics": [.french: "Vibrations et retours haptiques", .english: "Vibrations and haptic feedback"],
        "settings.haptics.footer": [.french: "Active ou désactive tous les retours haptiques de l'app (navigation, succès, erreurs, avertissements, actions importantes).", .english: "Turns all of the app's haptic feedback on or off (navigation, success, errors, warnings, important actions)."],
        "settings.notifications": [.french: "Notifications", .english: "Notifications"],
        "settings.notifications.master": [.french: "Autoriser les notifications", .english: "Allow notifications"],
        "settings.notifications.reply": [.french: "Réponse terminée", .english: "Finished reply"],
        "settings.notifications.error": [.french: "Erreurs", .english: "Errors"],
        "settings.conversations": [.french: "Conversations", .english: "Conversations"],
        "settings.conversations.sync": [.french: "Synchronisation", .english: "Sync"],
        "settings.conversations.clear": [.french: "Effacer toutes les conversations", .english: "Clear all conversations"],
        "settings.appearance": [.french: "Apparence", .english: "Appearance"],
        "settings.toasts": [.french: "Messages temporaires (toasts)", .english: "Temporary messages (toasts)"],
        "settings.toasts.duration": [.french: "Durée", .english: "Duration"],
        "settings.language": [.french: "Langue", .english: "Language"],
        "settings.server": [.french: "Serveur", .english: "Server"],
        "settings.server.address": [.french: "Adresse du serveur", .english: "Server address"],
        "settings.server.key": [.french: "Clé API", .english: "API key"],
        "settings.server.footer": [.french: "Ta clé n'est jamais envoyée à Anthropic ni stockée dans le code de l'app : elle reste uniquement dans le Trousseau de cet iPhone.", .english: "Your key is never sent to Anthropic nor stored in the app's code: it stays only in this iPhone's Keychain."],
        "settings.other": [.french: "Autres réglages", .english: "Other settings"],
        "settings.about": [.french: "À propos de Syntax", .english: "About Syntax"],
        "list.title": [.french: "Syntax", .english: "Syntax"],
        "list.search": [.french: "Rechercher", .english: "Search"],
        "list.edit": [.french: "Modifier", .english: "Edit"],
        "list.done": [.french: "Terminé", .english: "Done"],
        "list.new": [.french: "Nouveau", .english: "New"],
        "list.empty": [.french: "Aucune conversation. Touche « + Nouveau » pour commencer.", .english: "No conversations yet. Tap “+ New” to start."],
        "list.delete.selected": [.french: "Supprimer la sélection", .english: "Delete selection"],
        "common.cancel": [.french: "Annuler", .english: "Cancel"],
        "common.save": [.french: "Enregistrer", .english: "Save"],
        "common.delete": [.french: "Supprimer", .english: "Delete"],
        "common.rename": [.french: "Renommer", .english: "Rename"],
        "chat.placeholder": [.french: "Écris ton message", .english: "Type your message"],
        "toast.renamed": [.french: "Conversation renommée", .english: "Conversation renamed"],
        "toast.deleted": [.french: "Conversation supprimée", .english: "Conversation deleted"],
        "toast.deleted.plural": [.french: "Conversations supprimées", .english: "Conversations deleted"],
    ]

    static func t(_ key: String) -> String {
        table[key]?[current] ?? table[key]?[.french] ?? key
    }
}

func t(_ key: String) -> String { L.t(key) }
