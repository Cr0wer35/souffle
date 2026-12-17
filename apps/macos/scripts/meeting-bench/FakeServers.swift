import Foundation
import Network
import SouffleCore
import os

/// La règle du serveur de Souffle pour les réunions : un jeton dure une demi-heure au plus, compte en entier tant qu'il
/// n'est pas déclaré, et chaque source en a un nombre par jour (`server/src/usage/quota.rs`). Les réponses mettent le
/// temps d'un vrai réseau.
final class FakeSouffle: TranscriptionTokenServer {
    private struct Row { let kind: String; let allowed: Int; var reported: Int? }
    private static let allowance = 3 * 3600
    /// Jetons par jour et par compte, dictée comprise, comme le serveur par défaut.
    private static let tokensPerDay = 300
    /// Par source de réunion.
    private static let meetingTokensPerDay = 30
    private let rows = OSAllocatedUnfairLock(initialState: [UUID: Row]())
    /// Ce qu'un jeton laisse à son socket, quand un scénario veut l'épuiser.
    let cap = OSAllocatedUnfairLock(initialState: 1800)
    /// Vrai : les réglages donnés avec le jeton ne se lisent pas.
    let givesUnreadableSettings = OSAllocatedUnfairLock(initialState: false)

    var unreported: Int { rows.withLock { $0.values.filter { $0.reported == nil }.count } }
    var minted: Int { rows.withLock { $0.count } }
    var reportedSeconds: Int { rows.withLock { $0.values.compactMap(\.reported).reduce(0, +) } }

    func mint(_ needs: TranscriptionNeeds, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        try await travel()
        let kind = TranscriptionTokenRequest(needs, tokenId: id).purpose
        let cap = cap.withLock { $0 }
        let seconds: Int? = rows.withLock { rows in
            let same = rows.values.filter { $0.kind == kind }
            let used = same.reduce(0) { $0 + ($1.reported ?? $1.allowed) }
            let left = min(Self.allowance - used, cap)
            guard left > 0, rows.count < Self.tokensPerDay, same.count < Self.meetingTokensPerDay else { return nil }
            rows[id] = Row(kind: kind, allowed: left)
            return left
        }
        try await travel()
        guard let seconds else { throw .dailyLimitReached }
        return try answer(id, seconds: seconds)
    }

    /// La réponse du serveur, en JSON, lue par le code de l'app ; illisible, `SouffleAPIClient` en fait la même erreur.
    private func answer(_ id: UUID, seconds: Int) throws(SouffleAPIError) -> TranscriptionToken {
        let settings = givesUnreadableSettings.withLock { $0 } ? #"{"model_id":"bench"}"# : #"[["model_id","bench"],["commit_strategy","vad"]]"#
        let json = #"{"token_id":"\#(id)","token":"bench","max_seconds":\#(seconds),"settings":\#(settings)}"#
        do { return try SouffleAPIRequest.decode(TranscriptionToken.self, from: Data(json.utf8)) } catch { throw .internal }
    }

    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError) {
        try await travel()
        rows.withLock { if $0[usage.tokenId]?.reported == nil { $0[usage.tokenId]?.reported = Int(usage.seconds.rounded(.up)) } }
        try await travel()
    }

    private func travel() async throws(SouffleAPIError) {
        if FakeScribe.shared.souffleIsDown { throw .offline }
        try? await Task.sleep(for: .milliseconds(Int.random(in: 10...60)))
    }
}

/// Le même nom que dans l’app : `ScribeConnector` y prend ses jetons.
enum SouffleServer {
    static let fake = FakeSouffle()
    static let transcriptionTokens = TranscriptionTokens(server: fake, saved: [:]) { _ in }
}

/// ElevenLabs tel que l'app le voit : il « entend » les mots numérotés, les valide toutes les 3 s ou à la demande, datés
/// depuis le début de la session. Envoie les deux formes de mots datés ; l'app ne garde que celle de la source.
final class FakeScribe: @unchecked Sendable {
    static let shared = FakeScribe()

    private let queue = DispatchQueue(label: "bench.scribe")
    private var listener: NWListener?
    private var connections: [Connection] = []
    private var refusing = false
    /// ElevenLabs seul est en panne : le serveur de Souffle répond et donne des jetons.
    private var souffleAnswers = false
    private var frozen = false
    private(set) var opened = 0
    /// Faux : un serveur qui ignore les pings. Rien ne dit encore ce que fait ElevenLabs.
    var answersPings = true
    /// Le temps que mettent les mots datés après la fin d'une phrase, en secondes.
    var datedAfter = 0.5
    /// Secondes d'audio transcrites par seconde : 19 s renvoyées d'un coup ne reviennent pas d'un coup.
    var speed = Double.infinity
    /// ElevenLabs ferme le socket quand son jeton est épuisé.
    private var lifetime = 1800.0

    var souffleIsDown: Bool { queue.sync { (refusing || frozen) && !souffleAnswers } }

    func listen(on port: UInt16) throws {
        let webSocket = NWProtocolWebSocket.Options()
        webSocket.autoReplyPing = false
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [self] in accept($0) }
        listener.start(queue: queue)
        self.listener = listener
    }

    /// Coupure nette : les connexions tombent, les suivantes passent.
    func cut() { queue.async { [self] in dropAll() } }

    /// Réseau absent, et dit comme tel : tout est refusé.
    func refuse(for seconds: Double, souffleAnswers: Bool = false) async {
        queue.sync { refusing = true; self.souffleAnswers = souffleAnswers; dropAll() }
        try? await Task.sleep(for: .seconds(seconds))
        queue.sync { refusing = false; self.souffleAnswers = false }
    }

    /// Réseau muet (Wi-Fi changé, tunnel, Mac réveillé) : rien ne tombe, rien ne répond. Les connexions d'avant et celles
    /// tentées pendant ce temps ne revivent jamais.
    func freeze(for seconds: Double) async {
        queue.sync { frozen = true; connections.forEach { $0.dead = true } }
        try? await Task.sleep(for: .seconds(seconds))
        queue.sync { frozen = false }
    }

    func limitSockets(to seconds: Double) {
        queue.sync { lifetime = seconds }
        SouffleServer.fake.cap.withLock { $0 = Int(seconds) }
    }

    private func dropAll() {
        connections.filter { !$0.dead }.forEach { $0.link.forceCancel() }
        connections.removeAll { !$0.dead }
    }

    private func accept(_ link: NWConnection) {
        if refusing { link.forceCancel(); return }
        let connection = Connection(link)
        connections.append(connection)
        // Gardée sans jamais répondre à la poignée de main.
        if frozen { connection.dead = true; return }
        link.stateUpdateHandler = { [self] state in
            guard case .ready = state else { return }
            opened += 1
            connection.send(["message_type": "session_started", "session_id": "bench"])
            connection.receive(on: queue)
            connection.closeWhenIdle(on: queue)
            queue.asyncAfter(deadline: .now() + lifetime) { link.forceCancel() }
        }
        link.start(queue: queue)
    }
}

/// Une session : ce qu'elle a reçu, et les mots pas encore validés.
private final class Connection: @unchecked Sendable {
    let link: NWConnection
    var dead = false
    private var samples = 0
    private var sinceCommit = 0
    private var current: (sample: Int16, start: Int, count: Int)?
    private var words: [[String: Any]] = []
    private var segment = 0
    /// Quand tout ce qui est reçu sera transcrit.
    private var busyUntil = 0.0
    private var lastHeardAt = Connection.now
    private var lastAnswerAt = 0.0
    /// Numérotées par ordre d'apparition dans la session, comme le fait ElevenLabs.
    private var voices: [Int] = []
    private static let rate = 16_000
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ link: NWConnection) { self.link = link }

    /// Les réponses partent dans l'ordre où elles sont données.
    func send(_ message: [String: Any], after delay: Double = 0) {
        let data = try! JSONSerialization.data(withJSONObject: message)
        lastAnswerAt = max(lastAnswerAt + 0.002, Self.now + delay)
        link.queue?.asyncAfter(deadline: .now() + lastAnswerAt - Self.now) { [self] in
            if !dead { write(data, .text) }
        }
    }

    private func write(_ data: Data?, _ opcode: NWProtocolWebSocket.Opcode) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: opcode)
        link.send(content: data, contentContext: .init(identifier: "m", metadata: [metadata]), completion: .idempotent)
    }

    func receive(on queue: DispatchQueue) {
        link.receiveMessage { [self] data, context, _, error in
            guard error == nil else { link.cancel(); return }
            if !dead {
                let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                switch metadata?.opcode {
                case .ping:
                    if FakeScribe.shared.answersPings { link.queue?.asyncAfter(deadline: .now() + 0.1) { [self] in if !dead { write(data, .pong) } } }
                case .close: link.cancel(); return
                default: if let data { hear(data) }
                }
            }
            receive(on: queue)
        }
    }

    /// ElevenLabs ferme après 15 s sans rien recevoir.
    func closeWhenIdle(on queue: DispatchQueue) {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !dead else { return }
            if Self.now - lastHeardAt > 15 { link.cancel() } else { closeWhenIdle(on: queue) }
        }
    }

    private func hear(_ message: Data) {
        lastHeardAt = Self.now
        guard let object = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
              let audio = (object["audio_base_64"] as? String).flatMap({ Data(base64Encoded: $0) }) else { return }
        busyUntil = max(busyUntil, Self.now) + Double(audio.count / 2) / Double(Self.rate) / FakeScribe.shared.speed
        audio.withUnsafeBytes { raw in
            for sample in raw.bindMemory(to: Int16.self) {
                if current?.sample == sample { current!.count += 1 } else {
                    endWord()
                    current = (sample, samples, 1)
                }
                samples += 1
                sinceCommit += 1
            }
        }
        // L'audio est traité par morceaux d'une seconde, deux au début : la fin n'est entendue qu'avec la suite, ou un commit.
        let heard = Double(samples) / Double(Self.rate) - (samples < 3 * Self.rate ? 2 : 1)
        if words.contains(where: { ($0["end"] as! Double) <= heard }) { send(["message_type": "partial_transcript", "text": "…"], after: max(0, busyUntil - Self.now) + 0.2) }
        if object["commit"] as? Bool == true { endWord(); commit() } else if sinceCommit >= 3 * Self.rate { commit() }
    }

    /// Un mot entendu à moitié ou plus est compris.
    private func endWord() {
        defer { current = nil }
        guard let current, current.sample != 0, current.count * 2 >= Self.rate / 2 else { return }
        let number = abs(Int(current.sample))
        let voice = number / FakeMac.wordsPerVoice % 2
        if !voices.contains(voice) { voices.append(voice) }
        words.append(["type": "word", "text": "w\(number)", "speaker_id": "speaker_\(voices.firstIndex(of: voice)!)",
                      "start": Double(current.start) / Double(Self.rate),
                      "end": Double(current.start + current.count) / Double(Self.rate)])
    }

    private func commit() {
        sinceCommit = 0
        // Rien n'a été dit : rien n'est validé. ElevenLabs ne promet pas le contraire.
        guard !words.isEmpty else { return }
        let datedAfter = max(0, busyUntil - Self.now) + FakeScribe.shared.datedAfter
        let text = words.compactMap { $0["text"] as? String }.joined(separator: " ")
        send(["message_type": "committed_transcript", "text": text, "segment_index": segment], after: datedAfter - 0.2)
        send(["message_type": "committed_transcript_with_timestamps", "text": text, "words": words], after: datedAfter - 0.1)
        send(["message_type": "diarized_transcript", "segment_index": segment, "text": text, "words": words], after: datedAfter)
        segment += 1
        words = []
    }
}
