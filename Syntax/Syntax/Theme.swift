import SwiftUI

enum Theme {
    static let gradient = LinearGradient(colors: [Color(red: 1, green: 0.78, blue: 0.20), Color(red: 1, green: 0.38, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let accent = Color.orange
    static let background = Color(red: 0.055, green: 0.055, blue: 0.075)
    static let card = Color.white.opacity(0.07)
    static let stroke = Color.white.opacity(0.12)
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [Color.orange.opacity(0.16), .clear], center: .topTrailing, startRadius: 0, endRadius: 460)
        }.ignoresSafeArea()
    }
}

struct CircleIconLabel: View {
    let systemName: String
    var size: CGFloat = 42
    var enabled = true
    var body: some View {
        ZStack {
            Circle().fill(Theme.gradient).opacity(enabled ? 1 : 0.22)
            Image(systemName: systemName).font(.system(size: size * 0.39, weight: .bold)).foregroundStyle(enabled ? Color.black : Color.secondary)
        }.frame(width: size, height: size).shadow(color: .orange.opacity(enabled ? 0.25 : 0), radius: 7, y: 2)
    }
}

struct SettingsIcon: View {
    let name: String
    var body: some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black)
            .frame(width: 32, height: 32).background(Theme.gradient, in: RoundedRectangle(cornerRadius: 9))
    }
}
