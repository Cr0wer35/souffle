import Foundation

/// Les deux appels du serveur dont `TranscriptionTokens` a besoin.
public protocol TranscriptionTokenServer: Sendable {
    /// Le jeton porte `id`, choisi ici.
    func mint(_ purpose: ElevenLabsRequest.Purpose, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken
    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError)
}

/// Demande les jetons de transcription et déclare ce qui a été utilisé. Un jeton jamais déclaré compte en entier
/// (10 minutes pour une dictée, des heures pour une réunion) : chacun est donc noté avant d'être demandé, sous un nom
/// choisi ici, et la note ne part qu'une fois la déclaration reçue par le serveur. Ce qui reste est renvoyé avant le jeton suivant, et au
/// lancement. Seuls des identifiants et des secondes sont gardés, jamais un jeton.
public actor TranscriptionTokens {
    private let server: any TranscriptionTokenServer
    private let save: @Sendable ([UUID: Double]) -> Void
    /// Combien de temps attendre l'ancien socket d'un flux : il laisse 4 s aux derniers mots, et une réunion ne garde que
    /// 20 s d'audio à renvoyer.
    private let releaseLimit: Duration
    /// Secondes connues de chaque jeton pas encore déclaré.
    private var seconds: [UUID: Double] {
        didSet { if seconds != oldValue { save(seconds) } }
    }
    /// Jetons demandés dont le socket n'est pas fermé, et leur flux : jamais déclarés, le serveur garderait ce premier
    /// nombre.
    private var open: [UUID: ElevenLabsRequest.Purpose] = [:]
    /// Combien de temps laisser passer un flux qui se reconnecte : au-delà, l'audio gardé du suivant se perdrait.
    private let turnLimit: Duration
    /// Flux de réunion qui attendent un jeton, par source, servis dans l'ordre : le plus ancien a ses derniers mots à
    /// envoyer, et deux reprises rapprochées ne se prennent pas le jeton l'une à l'autre.
    private var lines: [ElevenLabsRequest.Purpose: [UUID]] = [:]
    private var reporting: Task<SouffleAPIError?, Never>?

    /// `saved` : ce que le lancement précédent n'a pas pu déclarer ; ses sockets sont tous fermés.
    public init(server: any TranscriptionTokenServer, saved: [UUID: Double], releaseLimit: Duration = .seconds(6),
                turnLimit: Duration = .seconds(10), save: @escaping @Sendable ([UUID: Double]) -> Void) {
        self.server = server
        self.releaseLimit = releaseLimit
        self.turnLimit = turnLimit
        self.save = save
        seconds = saved
    }

    /// Un jeton pour un socket. Va jusqu'au bout même si la dictée est annulée entre-temps : une demande coupée en
    /// route laisserait un jeton que personne ne déclarerait.
    /// `stream` : le flux d'une réunion, qui garde sa place d'un essai à l'autre jusqu'au jeton ou à `leave`.
    public func token(for purpose: ElevenLabsRequest.Purpose, session: String,
                      stream: UUID? = nil) async throws(SouffleAPIError) -> TranscriptionToken {
        // Une dictée n'attend pas la précédente : son jeton ne retient que dix minutes de la journée.
        guard purpose != .dictation else { return try await grantedToken(for: purpose, session: session) }
        let place = stream ?? UUID()
        if lines[purpose]?.contains(place) != true { lines[purpose, default: []].append(place) }
        defer { if stream == nil { leave(place) } }
        let deadline = ContinuousClock.now + turnLimit
        while lines[purpose]?.first != place, ContinuousClock.now < deadline { try await pause() }
        let token = try await grantedToken(for: purpose, session: session)
        leave(place)
        return token
    }

    /// Ce flux ne demandera plus de jeton.
    public func leave(_ stream: UUID) {
        for purpose in lines.keys { lines[purpose]?.removeAll { $0 == stream } }
    }

    /// « Limite du jour » n'est vrai que si aucun de nos jetons ne comptait, ni au départ de la demande, ni au retour du
    /// refus : pour une réunion, un seul retient tout ce qui reste du jour, et le socket précédent du flux finit
    /// peut-être ses derniers mots (casque branché, pause puis reprise). On attend qu'il soit rendu, puis on redemande.
    private func grantedToken(for purpose: ElevenLabsRequest.Purpose, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        let deadline = ContinuousClock.now + releaseLimit
        while true {
            // D'abord ce qui attend, pour que le quota soit juste. Serveur injoignable : inutile de l'appeler une fois de plus.
            if let unreachable = await reportClosed(session: session) { throw unreachable }
            let before = counting(purpose)
            do {
                return try await mintToTheEnd(purpose, session: session)
            } catch .dailyLimitReached {
                let after = counting(purpose)
                // Une dictée ne fait pas attendre, et son jeton d'avant ne retenait que dix minutes.
                guard purpose != .dictation, !before.isEmpty || !after.isEmpty else { throw .dailyLimitReached }
                // Toujours pas rendu : attendre encore peut suffire, la limite du jour n'est pas prouvée.
                guard ContinuousClock.now < deadline else { throw .rateLimited }
                while !after.isEmpty, counting(purpose) == after, ContinuousClock.now < deadline { try await pause() }
            }
        }
    }

    /// Les secondes d'un socket qui dure : après un arrêt brutal, ce sont elles qui seront déclarées.
    public func progressed(_ id: UUID, seconds count: Double) {
        guard open[id] != nil else { return }
        seconds[id] = count
    }

    /// Le socket est fermé. Rend la main dès que c'est noté ; la déclaration part ensuite, sans retenir la dictée.
    public func closed(_ id: UUID, seconds count: Double, session: String) {
        guard open.removeValue(forKey: id) != nil else { return }
        seconds[id] = count
        Task { await reportClosed(session: session) }
    }

    /// Déclare ce qui attend : au lancement, et après une panne.
    public func reportPending(session: String) async {
        _ = await reportClosed(session: session)
    }

    private func mintToTheEnd(_ purpose: ElevenLabsRequest.Purpose, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        try await Task { await mint(purpose, session: session) }.value.get()
    }

    private func mint(_ purpose: ElevenLabsRequest.Purpose, session: String) async -> Result<TranscriptionToken, SouffleAPIError> {
        let id = UUID()
        open[id] = purpose
        seconds[id] = 0
        do throws(SouffleAPIError) {
            return .success(try await server.mint(purpose, id: id, session: session))
        } catch {
            if error.mayPassOnRetry {
                // Délai dépassé, réseau coupé : le jeton existe peut-être, et personne ne s'en servira. Il est rendu.
                closed(id, seconds: 0, session: session)
            } else {
                open[id] = nil
                seconds[id] = nil
            }
            return .failure(error)
        }
    }

    /// Nos jetons de ce flux, ou dont le flux n'est plus connu, pas encore déclarés : le serveur les compte en entier.
    private func counting(_ purpose: ElevenLabsRequest.Purpose) -> Set<UUID> {
        Set(seconds.keys.filter { open[$0] == nil || open[$0] == purpose })
    }

    /// Annulée (dictée abandonnée, réunion arrêtée) : plus personne n'attend ce jeton.
    private func pause() async throws(SouffleAPIError) {
        do { try await Task.sleep(for: .milliseconds(50)) } catch { throw .rateLimited }
    }

    /// Une déclaration à la fois : un appel qui arrive pendant une autre l'attend, puis envoie ce qui reste. Rend la
    /// panne si le serveur n'a pas pu être joint.
    private func reportClosed(session: String) async -> SouffleAPIError? {
        while let reporting {
            if let unreachable = await reporting.value { return unreachable }
        }
        guard seconds.keys.contains(where: { open[$0] == nil }) else { return nil }
        let task = Task { await sendClosed(session: session) }
        reporting = task
        return await task.value
    }

    private func sendClosed(session: String) async -> SouffleAPIError? {
        // Remis à nil ici, avant que les appels en attente ne reprennent.
        defer { reporting = nil }
        for id in Array(seconds.keys) where open[id] == nil {
            // Relu ici : un socket a pu se fermer pendant la déclaration d'avant.
            guard let count = seconds[id] else { continue }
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
