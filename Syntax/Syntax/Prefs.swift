import Foundation

enum Prefs {
    static var vibrations: Bool { get { UserDefaults.standard.object(forKey: "vibrationsEnabled") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "vibrationsEnabled") } }
    static var notifications: Bool { get { UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "notificationsEnabled") } }
    static var notifySuccess: Bool { get { UserDefaults.standard.object(forKey: "notifySuccess") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "notifySuccess") } }
    static var notifyError: Bool { get { UserDefaults.standard.object(forKey: "notifyError") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "notifyError") } }
    static var hideTabBarInChat: Bool { get { UserDefaults.standard.object(forKey: "hideTabBarInChat") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "hideTabBarInChat") } }
    static var toastsEnabled: Bool { get { UserDefaults.standard.object(forKey: "toastsEnabled") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "toastsEnabled") } }
    static var toastDuration: Double { get { min(max(UserDefaults.standard.object(forKey: "toastDuration") as? Double ?? 2.5, 1), 8) } set { UserDefaults.standard.set(min(max(newValue, 1), 8), forKey: "toastDuration") } }
    static var toastProgress: Bool { get { UserDefaults.standard.object(forKey: "toastProgress") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "toastProgress") } }
    static var animationsEnabled: Bool { get { getBool("animationsEnabled", true) } set { UserDefaults.standard.set(newValue, forKey: "animationsEnabled") } }
    static var language: String { get { UserDefaults.standard.string(forKey: "appLanguage") ?? "fr" } set { UserDefaults.standard.set(newValue, forKey: "appLanguage") } }
    private static func getBool(_ key: String, _ fallback: Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? fallback }
}
