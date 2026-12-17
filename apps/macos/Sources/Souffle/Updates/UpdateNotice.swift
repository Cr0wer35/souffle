import AppKit
import Observation
import SouffleCore

/// Une nouvelle version est-elle sortie ? Demandé au site au lancement, puis une fois par jour, sans rien dire de ce Mac
/// ni du compte. Le site ne donne qu'un numéro : la page ouverte est toujours celle de Souffle, écrite dans l'app.
/// Sans réponse, rien ne se voit.
@MainActor
@Observable
final class UpdateNotice {
    static let shared = UpdateNotice()

    private(set) var version: AppVersion?
    @ObservationIgnored private var watching: Task<Void, Never>?

    func watch() {
        guard watching == nil else { return }
        watching = Task {
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: .seconds(24 * 3_600))
            }
        }
    }

    func openPage() {
        NSWorkspace.shared.open(SouffleSite.download)
    }

    private func check() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (answer, response) = try? await session.data(from: SouffleSite.version),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        version = AppVersion.newer(than: SouffleServer.appVersion, in: answer)
    }

    /// Outil de développement (`--render-screens`).
    func showForRendering(_ version: AppVersion?) {
        self.version = version
    }
}
