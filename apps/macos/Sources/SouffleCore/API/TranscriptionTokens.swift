import Foundation

/// Les deux appels du serveur dont `TranscriptionTokens` a besoin.
public protocol TranscriptionTokenServer: Sendable {
    func mint(_ purpose: ElevenLabsRequest.Purpose, session: String) async throws(SouffleAPIError) -> TranscriptionToken
    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError)
}

/// Demande les jetons de transcription et déclare ce qui a été utilisé. Un jeton jamais déclaré compte en entier
/// (10 minutes pour une dictée, des heures pour une réunion) : chacun est donc noté dès qu'il existe, et la note ne
/// part qu'une fois la déclaration reçue par le serveur. Ce qui reste est renvoyé avant le jeton suivant, et au
/// lancement. Seuls des identifiants et des secondes sont gardés, jamais un jeton.
public actor TranscriptionTokens {
    private let server: any TranscriptionTokenServer
    private let save: @Sendable ([UUID: Double]) -> Void
    /// Secondes connues de chaque jeton pas encore déclaré.
    private var seconds: [UUID: Double] {
        didSet { if seconds != oldValue { save(seconds) } }
    }
    /// Sockets encore ouverts : jamais déclarés, le serveur garderait ce premier nombre.
    private var open: Set<UUID> = []
    private var reporting: Task<SouffleAPIError?, Never>?

    /// `saved` : ce que le lancement précédent n'a pas pu déclarer ; ses sockets sont tous fermés.
    public init(server: any TranscriptionTokenServer, saved: [UUID: Double], save: @escaping @Sendable ([UUID: Double]) -> Void) {
        self.server = server
        self.save = save
        seconds = saved
    }

    /// Un jeton pour un socket. Va jusqu'au bout même si la dictée est annulée entre-temps : une demande coupée en
    /// route laisserait un jeton que personne ne déclarerait.
    public func token(for purpose: ElevenLabsRequest.Purpose, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        // D'abord ce qui attend, pour que le quota soit juste. Serveur injoignable : inutile de l'appeler une fois de plus.
        if let unreachable = await reportClosed(session: session) { throw unreachable }
        return try await Task { await mint(purpose, session: session) }.value.get()
    }

    /// Les secondes d'un socket qui dure : après un arrêt brutal, ce sont elles qui seront déclarées.
    public func progressed(_ id: UUID, seconds count: Double) {
        guard open.contains(id) else { return }
        seconds[id] = count
    }

    /// Le socket est fermé. Rend la main dès que c'est noté ; la déclaration part ensuite, sans retenir la dictée.
    public func closed(_ id: UUID, seconds count: Double, session: String) {
        guard open.remove(id) != nil else { return }
        seconds[id] = count
        Task { await reportClosed(session: session) }
    }

    /// Déclare ce qui attend : au lancement, et après une panne.
    public func reportPending(session: String) async {
        _ = await reportClosed(session: session)
    }

    private func mint(_ purpose: ElevenLabsRequest.Purpose, session: String) async -> Result<TranscriptionToken, SouffleAPIError> {
        do throws(SouffleAPIError) {
            let token = try await server.mint(purpose, session: session)
            open.insert(token.tokenId)
            seconds[token.tokenId] = 0
            return .success(token)
        } catch {
            return .failure(error)
        }
    }

    /// Une déclaration à la fois : un appel qui arrive pendant une autre l'attend, puis envoie ce qui reste. Rend la
    /// panne si le serveur n'a pas pu être joint.
    private func reportClosed(session: String) async -> SouffleAPIError? {
        while let reporting {
            if let unreachable = await reporting.value { return unreachable }
        }
        guard seconds.keys.contains(where: { !open.contains($0) }) else { return nil }
        let task = Task { await sendClosed(session: session) }
        reporting = task
        return await task.value
    }

    private func sendClosed(session: String) async -> SouffleAPIError? {
        // Remis à nil ici, avant que les appels en attente ne reprennent.
        defer { reporting = nil }
        for (id, count) in seconds where !open.contains(id) {
            do throws(SouffleAPIError) {
                try await server.report(TranscriptionUsage(tokenId: id, seconds: count), session: session)
                seconds[id] = nil
            } catch .invalidRequest {
                // Jeton inconnu de ce compte (un autre s'est connecté depuis) : il ne sera jamais accepté.
                seconds[id] = nil
            } catch .offline, .timeout {
                return .offline
            } catch {
                return nil // gardé pour le prochain essai
            }
        }
        return nil
    }
}
