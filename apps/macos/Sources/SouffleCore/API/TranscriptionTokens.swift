import Foundation

/// Les deux appels du serveur dont `TranscriptionTokens` a besoin.
public protocol TranscriptionTokenServer: Sendable {
    /// Le jeton porte `id`, choisi ici.
    func mint(_ needs: TranscriptionNeeds, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken
    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError)
}

/// Demande les jetons de transcription et déclare ce qui a été utilisé. Un jeton jamais déclaré compte en entier
/// (10 minutes pour une dictée, 30 pour une réunion) : chacun est donc noté avant d'être demandé, sous un nom
/// choisi ici, et la note ne part qu'une fois la déclaration reçue par le serveur. Ce qui reste est renvoyé avant le jeton suivant, et au
/// lancement. Seuls des identifiants et des secondes sont gardés, jamais un jeton.
public actor TranscriptionTokens {
    private let server: any TranscriptionTokenServer
    private let save: @Sendable ([UUID: Double]) -> Void
    /// Combien de temps attendre l'ancien socket d'un flux : ses derniers mots mettent 4 à 6 s, et une réunion ne garde
    /// que 20 s d'audio à renvoyer.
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
    /// Les flux de réunion, par source, servis dans l'ordre : le plus ancien a ses derniers mots à envoyer, et deux
    /// reprises rapprochées ne se prennent pas le jeton l'une à l'autre. Un flux garde sa place d'un socket à l'autre.
    private var lines: [ElevenLabsRequest.Purpose: [UUID]] = [:]
    /// Le dernier jeton de chaque flux : tant que son socket est ouvert, il ne fait attendre personne.
    private var granted: [UUID: UUID] = [:]
    private var reporting: Task<SouffleAPIError?, Never>?

    /// `saved` : ce que le lancement précédent n'a pas pu déclarer ; ses sockets sont tous fermés.
    public init(server: any TranscriptionTokenServer, saved: [UUID: Double], releaseLimit: Duration = .seconds(8),
                turnLimit: Duration = .seconds(10), save: @escaping @Sendable ([UUID: Double]) -> Void) {
        self.server = server
        self.releaseLimit = releaseLimit
        self.turnLimit = turnLimit
        self.save = save
        seconds = saved
    }

    /// Un jeton pour un socket. Va jusqu'au bout même si la dictée est annulée entre-temps : une demande coupée en
    /// route laisserait un jeton que personne ne déclarerait.
    /// `stream` : le flux d'une réunion, qui garde sa place d'un essai et d'un socket à l'autre, jusqu'à `leave`.
    public func token(for needs: TranscriptionNeeds, session: String,
                      stream: UUID? = nil) async throws(SouffleAPIError) -> TranscriptionToken {
        let purpose = needs.purpose
        // Une dictée n'attend pas la précédente : son jeton ne retient que dix minutes de la journée.
        guard purpose != .dictation else { return try await grantedToken(for: needs, session: session) }
        let place = stream ?? UUID()
        if lines[purpose]?.contains(place) != true { lines[purpose, default: []].append(place) }
        defer { if stream == nil { leave(place) } }
        let token = try await grantedToken(for: needs, session: session, place: place)
        granted[place] = token.tokenId
        // Passé devant un flux qui ne revenait pas : c'est lui, maintenant, qu'on enregistre.
        if !isTurn(of: place, purpose) { lines[purpose] = [place] + lines[purpose, default: []].filter { $0 != place } }
        return token
    }

    /// Ce flux ne demandera plus de jeton.
    public func leave(_ stream: UUID) {
        for purpose in lines.keys { lines[purpose]?.removeAll { $0 == stream } }
        granted[stream] = nil
    }

    /// Aucun flux d'avant n'est entre deux sockets.
    private func isTurn(of place: UUID, _ purpose: ElevenLabsRequest.Purpose) -> Bool {
        lines[purpose, default: []].prefix { $0 != place }.allSatisfy { stream in
            granted[stream].map { open[$0] != nil } ?? false
        }
    }

    /// « Limite du jour » ou « semaine gratuite utilisée » n'est vrai que si aucun de nos jetons ne comptait, ni au départ de la demande, ni au retour du
    /// refus : pour une réunion, un seul retient une demi-heure, et le socket précédent du flux finit
    /// peut-être ses derniers mots (casque branché, pause puis reprise). On attend qu'il soit rendu, puis on redemande.
    private func grantedToken(for needs: TranscriptionNeeds, session: String,
                              place: UUID? = nil) async throws(SouffleAPIError) -> TranscriptionToken {
        let purpose = needs.purpose
        let turnDeadline = ContinuousClock.now + turnLimit
        var releaseDeadline: ContinuousClock.Instant?
        while true {
            if let place {
                while !isTurn(of: place, purpose), ContinuousClock.now < turnDeadline { try await pause() }
            }
            let deadline = releaseDeadline ?? .now + releaseLimit
            releaseDeadline = deadline
            // D'abord ce qui attend, pour que le quota soit juste. Serveur injoignable : inutile de l'appeler une fois de plus.
            if let unreachable = await reportClosed(session: session) { throw unreachable }
            let before = counting(purpose)
            do {
                return try await mintToTheEnd(needs, session: session)
            } catch let limit where limit == .dailyLimitReached || limit == .weeklyLimitReached {
                let after = counting(purpose)
                guard !before.isEmpty || !after.isEmpty else { throw limit }
                // Toujours pas rendu : attendre encore peut suffire, la limite n'est pas prouvée.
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

    private func mintToTheEnd(_ needs: TranscriptionNeeds, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        try await Task { await mint(needs, session: session) }.value.get()
    }

    private func mint(_ needs: TranscriptionNeeds, session: String) async -> Result<TranscriptionToken, SouffleAPIError> {
        let id = UUID()
        open[id] = needs.purpose
        seconds[id] = 0
        do throws(SouffleAPIError) {
            return .success(try await server.mint(needs, id: id, session: session))
        } catch {
            if error.mayPassOnRetry || error == .unreadableAnswer {
                // Délai dépassé, réseau coupé, réponse illisible : le jeton existe peut-être, et personne ne s'en servira. Il est rendu.
                closed(id, seconds: 0, session: session)
            } else {
                open[id] = nil
                seconds[id] = nil
            }
            return .failure(error)
        }
    }

    /// Nos jetons de ce flux, ou dont le flux n'est plus connu, pas encore déclarés : le serveur les compte en entier.
    /// Une dictée n'attend que celle qui finit : un jeton que le serveur ne laisse pas déclarer la bloquerait pour rien.
    private func counting(_ purpose: ElevenLabsRequest.Purpose) -> Set<UUID> {
        Set(seconds.keys.filter { open[$0] == purpose || (open[$0] == nil && purpose != .dictation) })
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
