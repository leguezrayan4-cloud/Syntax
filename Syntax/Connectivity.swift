import Foundation
import Network

/// Surveillance simple de la connexion réseau, utilisée pour vider la file
/// d'attente hors-ligne dès que le réseau revient.
@MainActor
final class Connectivity: ObservableObject {
    static let shared = Connectivity()

    @Published private(set) var isOnline = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "syntax.connectivity")
    private var onChange: ((Bool) -> Void)?
    private var started = false

    private init() {}

    func start(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let changed = self.isOnline != online
                self.isOnline = online
                if changed { self.onChange?(online) }
            }
        }
        monitor.start(queue: queue)
    }
}
