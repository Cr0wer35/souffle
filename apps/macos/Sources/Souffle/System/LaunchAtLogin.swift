import Observation
import ServiceManagement

/// Souffle s'ouvre avec le Mac. L'état est toujours relu auprès de macOS, jamais gardé ici : on peut le changer dans
/// Réglages Système › Général › Ouverture.
@MainActor
@Observable
final class LaunchAtLogin {
    enum Status {
        case on, off
        /// Inscrit, mais macOS attend l'accord de l'utilisateur dans Réglages Système.
        case needsApproval
    }

    private(set) var status = LaunchAtLogin.current

    private static var current: Status {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        case .notRegistered, .notFound: .off
        @unknown default: .off
        }
    }

    func refresh() {
        let current = Self.current
        if current != status { status = current }
    }

    /// Refusé par macOS : l'interrupteur revient où il était.
    func set(_ isOn: Bool) {
        defer { refresh() }
        guard Self.current != (isOn ? .on : .off) else { return }
        do {
            try isOn ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            Log.permissions.error("Open at login refused: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
