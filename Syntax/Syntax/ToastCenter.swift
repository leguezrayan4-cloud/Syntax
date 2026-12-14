import SwiftUI

enum ToastKind {
    case success, error, info

    var color: Color {
        switch self {
        case .success: return .green
        case .error: return .red
        case .info: return .orange
        }
    }

    var icon: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    let kind: ToastKind
    let message: String
    let duration: Double
}

/// Centre de notifications temporaires (toasts), affichées en haut à droite
/// de l'écran avec apparition/disparition animées et une barre de progression
/// indiquant le temps restant. Réellement configurable : activation et durée
/// (1 à 8 secondes) dans Réglages > Apparence.
@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published private(set) var current: ToastItem?

    private init() {}

    static let enabledKey = "toastsEnabled"
    static let durationKey = "toastDuration"
    static let minDuration: Double = 1
    static let maxDuration: Double = 8

    private var configuredDuration: Double {
        let stored = UserDefaults.standard.object(forKey: Self.durationKey) as? Double ?? 3
        return min(max(stored, Self.minDuration), Self.maxDuration)
    }

    private var isEnabled: Bool {
        (UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool) ?? true
    }

    func show(_ kind: ToastKind, _ message: String) {
        guard isEnabled else { return }
        let item = ToastItem(kind: kind, message: message, duration: configuredDuration)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            current = item
        }
        let id = item.id
        Task {
            try? await Task.sleep(nanoseconds: UInt64(item.duration * 1_000_000_000))
            if current?.id == id {
                withAnimation(.easeInOut(duration: 0.25)) { current = nil }
            }
        }
    }
}

struct ToastOverlay: View {
    @ObservedObject var center = ToastCenter.shared
    @State private var progress: CGFloat = 1

    var body: some View {
        VStack {
            if let toast = center.current {
                HStack(spacing: 10) {
                    Image(systemName: toast.kind.icon)
                        .foregroundStyle(toast.kind.color)
                    Text(toast.message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black.opacity(0.85))
                )
                .overlay(alignment: .bottom) {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(toast.kind.color)
                            .frame(width: proxy.size.width * progress, height: 3)
                    }
                    .frame(height: 3)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .offset(y: 2)
                }
                .padding(.trailing, 16)
                .padding(.top, 8)
                .frame(maxWidth: 320, alignment: .trailing)
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .onAppear {
                    progress = 1
                    withAnimation(.linear(duration: toast.duration)) {
                        progress = 0
                    }
                }
                .id(toast.id)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .allowsHitTesting(false)
    }
}
