import SwiftUI

enum ToastKind { case success, info, error
    var icon: String { switch self { case .success: return "checkmark.circle.fill"; case .info: return "info.circle.fill"; case .error: return "xmark.octagon.fill" } }
    var tint: Color { switch self { case .success: return .green; case .info: return .orange; case .error: return .red } }
}
struct ToastItem: Identifiable { let id = UUID(); let text: String; let kind: ToastKind }
@MainActor final class Toaster: ObservableObject {
    static let shared = Toaster()
    @Published private(set) var items: [ToastItem] = []
    func show(_ text: String, kind: ToastKind = .success) {
        switch kind {
        case .error: Haptics.play(.error)
        case .success: Haptics.play(.success)
        case .info: Haptics.play(.light)
        }
        guard Prefs.toastsEnabled else { return }
        let item = ToastItem(text: text, kind: kind)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { items.append(item) }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Prefs.toastDuration * 1_000_000_000))
            withAnimation(.easeOut(duration: 0.25)) { self?.items.removeAll { $0.id == item.id } }
        }
    }
}
struct ToastOverlay: View {
    @ObservedObject var toaster = Toaster.shared
    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(toaster.items) { item in
                HStack(spacing: 9) {
                    Image(systemName: item.kind.icon).foregroundStyle(item.kind.tint)
                    Text(item.text).font(.subheadline.weight(.medium)).lineLimit(2)
                }.padding(.horizontal, 14).padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }.padding(.top, 8).padding(.horizontal, 12).allowsHitTesting(false)
    }
}
