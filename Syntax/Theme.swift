import SwiftUI

/// Style terminal : fond bleu nuit du logo, jaune pour les accents.
enum Term {
    static let background = Color(red: 0.03, green: 0.04, blue: 0.06)
    static let panel      = Color(red: 0.07, green: 0.09, blue: 0.13)
    static let border     = Color(red: 0.16, green: 0.20, blue: 0.26)
    static let text       = Color(red: 0.90, green: 0.91, blue: 0.93)
    static let muted      = Color(red: 0.50, green: 0.55, blue: 0.62)
    static let accent     = Color(red: 1.00, green: 0.84, blue: 0.04)   // jaune du logo
    static let ok         = Color(red: 0.29, green: 0.87, blue: 0.50)

    static func mono(_ size: CGFloat = 15) -> Font {
        .custom("JetBrainsMonoRoman-Regular", size: size)
    }
}
