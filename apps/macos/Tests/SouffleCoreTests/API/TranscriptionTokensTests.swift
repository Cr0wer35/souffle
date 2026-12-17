import Foundation
import os
import Testing
@testable import SouffleCore

/// Le serveur tel que l'app le voit : il garde la première déclaration de chaque jeton, comme le vrai.
private final class FakeServer: TranscriptionTokenServer {
    struct State {
        var minted = 0
        var calls: [String] = []
        var reports: [UUID: Double] = [:]
        var reportFailure: SouffleAPIError?
        var mintFailure: SouffleAPIError?
        var mintDelay: Duration = .zero
        /// Le temps d'un refus entre le serveur et l'app, et celui d'une déclaration dans l'autre sens.
        var refusalDelay: Duration = .zero
        var reportDelay: Duration = .zero
        /// La réponse se perd après que le serveur a compté le jeton.
        var losesAnswer = false
        /// Jetons qui comptent en entier tant qu'ils ne sont pas déclarés.
        var counted: [UUID: ElevenLabsRequest.Purpose] = [:]
        /// Un jeton non déclaré prend toute la journée de son flux, comme pour les réunions d'un essai.
        var oneTokenHoldsTheDay = false
        /// Ce que le serveur répond quand un jeton retient tout : la semaine gratuite, pour un compte après l'essai.
        var limit = SouffleAPIError.dailyLimitReached
    }

    let state = OSAllocatedUnfairLock(initialState: State())

    var calls: [String] { state.withLock(\.calls) }
    var reports: [UUID: Double] { state.withLock(\.reports) }
    func set(_ change: @Sendable (inout State) -> Void) { state.withLock(change) }

    func mint(_ needs: TranscriptionNeeds, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        let purpose = needs.purpose
        let refusalDelay = state.withLock(\.refusalDelay)
        let (failure, delay, loses) = state.withLock { state -> (SouffleAPIError?, Duration, Bool) in
            state.calls.append("mint")
            if let failure = state.mintFailure { return (failure, .zero, false) }
            if state.oneTokenHoldsTheDay, state.counted.values.contains(purpose) { return (state.limit, .zero, false) }
            state.minted += 1
            state.counted[id] = purpose
            return (nil, state.mintDelay, state.losesAnswer)
        }
        if let failure {
            try? await Task.sleep(for: refusalDelay)
            throw failure
        }
        if loses { throw .timeout }
        // Coupée en route, la demande a quand même créé un jeton : sa réponse est perdue.
        do { try await Task.sleep(for: delay) } catch { throw .offline }
        return TranscriptionToken(tokenId: id, token: "single-use", maxSeconds: 600, settings: [])
    }

    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError) {
        let (failure, delay) = state.withLock { state in
            state.calls.append("report")
            return (state.reportFailure, state.reportDelay)
        }
        try? await Task.sleep(for: delay)
        if let failure { throw failure }
        state.withLock { state in
            state.counted[usage.tokenId] = nil
            if state.reports[usage.tokenId] == nil { state.reports[usage.tokenId] = usage.seconds }
        }
    }
}

/// Les règles des jetons ne regardent que le flux : ni la langue ni les hésitations.
private extension TranscriptionNeeds {
    static let dictation = TranscriptionNeeds(purpose: .dictation, language: nil)
    static func meeting(_ source: TranscriptSource) -> TranscriptionNeeds { .init(purpose: .meeting(source), language: nil) }
}

/// Ce qui est gardé sur le disque, lisible d'un « lancement » à l'autre.
private final class Disk: Sendable {
    let saved = OSAllocatedUnfairLock(initialState: [UUID: Double]())
    var content: [UUID: Double] { saved.withLock { $0 } }
}

@Suite("TranscriptionTokens")
struct TranscriptionTokensTests {
    private let server = FakeServer()
    private let disk = Disk()

    /// Un lancement de l'app : repart de ce que le précédent a laissé sur le disque.
    private func launch(releaseLimit: Duration = .seconds(5), turnLimit: Duration = .seconds(5)) -> TranscriptionTokens {
        TranscriptionTokens(server: server, saved: disk.content, releaseLimit: releaseLimit, turnLimit: turnLimit) { [disk] entries in
            disk.saved.withLock { $0 = entries }
        }
    }

    @Test("The seconds of a closed socket are reported once, then forgotten")
    func reportsOnce() async throws {
        let tokens = launch()
        let token = try await tokens.token(for: .dictation, session: "s")
        await tokens.closed(token.tokenId, seconds: 12.5, session: "s")
        await tokens.reportPending(session: "s")
        #expect(server.reports == [token.tokenId: 12.5])
        #expect(disk.content.isEmpty)
        await tokens.reportPending(session: "s")
        await tokens.closed(token.tokenId, seconds: 99, session: "s")
        await tokens.reportPending(session: "s")
        #expect(server.calls.filter { $0 == "report" }.count == 1)
    }

    @Test("A token is on disk from the moment it is minted: a crash still reports it at the next launch")
    func crash() async throws {
        let tokens = launch()
        let token = try await tokens.token(for: .meeting(.microphone), session: "s")
        #expect(disk.content == [token.tokenId: 0])
        await tokens.progressed(token.tokenId, seconds: 30)
        #expect(disk.content == [token.tokenId: 30])

        await launch().reportPending(session: "s")
        #expect(server.reports == [token.tokenId: 30])
        #expect(disk.content.isEmpty)
    }

    /// Le serveur garde la première déclaration : un « 0 » parti trop tôt offrirait toute la réunion.
    @Test("A socket still open is never reported, whatever else is")
    func openIsNotReported() async throws {
        let tokens = launch()
        let meeting = try await tokens.token(for: .meeting(.system), session: "s")
        let dictation = try await tokens.token(for: .dictation, session: "s")
        await tokens.closed(dictation.tokenId, seconds: 4, session: "s")
        await tokens.reportPending(session: "s")
        _ = try await tokens.token(for: .dictation, session: "s")
        #expect(server.reports == [dictation.tokenId: 4])
        #expect(disk.content[meeting.tokenId] == 0)
    }

    @Test("A report that failed stays on disk, and goes before the next token")
    func failedReport() async throws {
        let tokens = launch()
        let first = try await tokens.token(for: .dictation, session: "s")
        server.set { $0.reportFailure = .internal }
        await tokens.closed(first.tokenId, seconds: 7, session: "s")
        await tokens.reportPending(session: "s")
        #expect(disk.content == [first.tokenId: 7])

        server.set { $0.reportFailure = nil; $0.calls = [] }
        _ = try await tokens.token(for: .dictation, session: "s")
        #expect(server.calls == ["report", "mint"])
        #expect(server.reports == [first.tokenId: 7])
    }

    @Test("A failed report is sent again at the next launch")
    func failedReportNextLaunch() async throws {
        let tokens = launch()
        let token = try await tokens.token(for: .dictation, session: "s")
        server.set { $0.reportFailure = .offline }
        await tokens.closed(token.tokenId, seconds: 7, session: "s")
        await tokens.reportPending(session: "s")
        server.set { $0.reportFailure = nil }
        await launch().reportPending(session: "s")
        #expect(server.reports == [token.tokenId: 7])
        #expect(disk.content.isEmpty)
    }

    @Test("An unreachable server is said at once, without waiting for a second call")
    func unreachable() async throws {
        let tokens = launch()
        let token = try await tokens.token(for: .dictation, session: "s")
        server.set { $0.reportFailure = .offline; $0.calls = [] }
        await tokens.closed(token.tokenId, seconds: 1, session: "s")
        await #expect(throws: SouffleAPIError.offline) { try await tokens.token(for: .dictation, session: "s") }
        #expect(!server.calls.contains("mint"))
    }

    @Test("A report the server will never accept is dropped, and does not block a token")
    func unknownToken() async throws {
        let tokens = launch()
        let token = try await tokens.token(for: .dictation, session: "account A")
        server.set { $0.reportFailure = .invalidRequest }
        await tokens.closed(token.tokenId, seconds: 3, session: "account B")
        _ = try await tokens.token(for: .dictation, session: "account B")
        #expect(disk.content[token.tokenId] == nil)
    }

    /// Une demande coupée en route laisserait un jeton que personne ne déclare : il compterait 600 secondes.
    @Test("A dictation cancelled while its token is asked still gets it noted")
    func cancelledMint() async throws {
        let tokens = launch()
        server.set { $0.mintDelay = .milliseconds(100) }
        let asking = Task { try await tokens.token(for: .dictation, session: "s") }
        try await Task.sleep(for: .milliseconds(20))
        asking.cancel()
        let token = try await asking.value
        #expect(server.state.withLock(\.minted) == 1)
        #expect(disk.content == [token.tokenId: 0])
    }

    @Test("A refusal reaches the caller and leaves nothing to report")
    func refused() async {
        let tokens = launch()
        server.set { $0.mintFailure = .weeklyLimitReached }
        await #expect(throws: SouffleAPIError.weeklyLimitReached) { try await tokens.token(for: .dictation, session: "s") }
        #expect(disk.content.isEmpty)
    }

    /// Sinon une réponse trop lente coûterait dix minutes de dictée, ou la journée de réunions.
    @Test("A token whose answer was lost is given back")
    func lostAnswer() async throws {
        let tokens = launch()
        server.set { $0.losesAnswer = true; $0.oneTokenHoldsTheDay = true }
        await #expect(throws: SouffleAPIError.timeout) {
            try await tokens.token(for: .meeting(.microphone), session: "s")
        }
        server.set { $0.losesAnswer = false }
        _ = try await tokens.token(for: .meeting(.microphone), session: "s")
        #expect(server.reports.values.elementsEqual([0]))
        #expect(server.state.withLock(\.counted).count == 1)
    }

    /// Casque branché en réunion, pause puis reprise : le nouveau socket s'ouvre pendant que l'ancien finit.
    @Test("A stream refused while its previous socket finishes waits for it, then gets its token")
    func waitsForItsPreviousSocket() async throws {
        let tokens = launch()
        server.set { $0.oneTokenHoldsTheDay = true }
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        let other = try await tokens.token(for: .meeting(.system), session: "s")
        let next = Task { try await tokens.token(for: .meeting(.microphone), session: "s") }
        try await Task.sleep(for: .milliseconds(150))
        await tokens.closed(first.tokenId, seconds: 60, session: "s")
        let second = try await next.value
        #expect(second.tokenId != first.tokenId)
        #expect(server.reports == [first.tokenId: 60])
        #expect(disk.content == [other.tokenId: 0, second.tokenId: 0])
    }

    /// Deux reprises rapprochées : la deuxième est refusée à cause du jeton que la première vient de recevoir.
    @Test("Two requests of a stream wait for the same socket, and are served in order")
    func servedInOrder() async throws {
        let tokens = launch()
        server.set {
            $0.oneTokenHoldsTheDay = true
            $0.refusalDelay = .milliseconds(30)
            $0.reportDelay = .milliseconds(80)
        }
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        let served = OSAllocatedUnfairLock(initialState: [String]())
        func ask(_ name: String) -> Task<Void, any Error> {
            Task {
                let token = try await tokens.token(for: .meeting(.microphone), session: "s")
                served.withLock { $0.append(name) }
                try await Task.sleep(for: .milliseconds(120))
                await tokens.closed(token.tokenId, seconds: 2, session: "s")
            }
        }
        let second = ask("second")
        try await Task.sleep(for: .milliseconds(20))
        let third = ask("third")
        try await Task.sleep(for: .milliseconds(100))
        await tokens.closed(first.tokenId, seconds: 60, session: "s")
        try await second.value
        try await third.value
        #expect(served.withLock { $0 } == ["second", "third"])
    }

    /// Pause pendant une coupure : les derniers mots d'avant passent avant la reprise, qui prendrait le jeton de la journée.
    @Test("A stream that retries keeps its place; the next one waits for it, not for ever")
    func keepsItsPlace() async throws {
        let tokens = launch(turnLimit: .milliseconds(400))
        let paused = UUID()
        server.set { $0.mintFailure = .offline }
        await #expect(throws: SouffleAPIError.offline) { try await tokens.token(for: .meeting(.microphone), session: "s", stream: paused) }
        server.set { $0.mintFailure = nil; $0.oneTokenHoldsTheDay = true }
        let resumed = Task { try await tokens.token(for: .meeting(.microphone), session: "s", stream: UUID()) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.state.withLock(\.minted) == 0)
        let last = try await tokens.token(for: .meeting(.microphone), session: "s", stream: paused)
        await tokens.closed(last.tokenId, seconds: 5, session: "s")
        let token = try await resumed.value
        await tokens.closed(token.tokenId, seconds: 5, session: "s")

        server.set { $0.mintFailure = .offline }
        await #expect(throws: SouffleAPIError.offline) { try await tokens.token(for: .meeting(.microphone), session: "s", stream: paused) }
        server.set { $0.mintFailure = nil }
        _ = try await tokens.token(for: .meeting(.microphone), session: "s", stream: UUID())
    }

    @Test("A dictation refused for the day is told at once, even if a report is late")
    func dictationDoesNotWait() async throws {
        let tokens = launch(releaseLimit: .seconds(30))
        let first = try await tokens.token(for: .dictation, session: "s")
        server.set { $0.reportFailure = .internal; $0.mintFailure = .dailyLimitReached }
        await tokens.closed(first.tokenId, seconds: 5, session: "s")
        let asked = ContinuousClock.now
        await #expect(throws: SouffleAPIError.dailyLimitReached) { try await tokens.token(for: .dictation, session: "s") }
        #expect(asked.duration(to: .now) < .seconds(5))
    }

    /// Il reste cinq minutes, et la dictée d'avant finit ses derniers mots : son jeton en retient dix.
    @Test("A dictation refused while another one finishes waits for it: the day, or the free week, is not used up",
          arguments: [SouffleAPIError.dailyLimitReached, .weeklyLimitReached])
    func dictationWaitsForTheOtherOne(limit: SouffleAPIError) async throws {
        let tokens = launch()
        server.set { $0.oneTokenHoldsTheDay = true; $0.limit = limit }
        let first = try await tokens.token(for: .dictation, session: "s")
        let next = Task { try await tokens.token(for: .dictation, session: "s") }
        try await Task.sleep(for: .milliseconds(100))
        await tokens.closed(first.tokenId, seconds: 5, session: "s")
        #expect(try await next.value.tokenId != first.tokenId)
    }

    /// La connexion d'avant la pause tombe pendant ses derniers mots : la reprise ne prend pas le jeton de la journée
    /// avant elle.
    @Test("A stream between two sockets keeps its place, even after a first token")
    func keepsItsPlaceAfterAToken() async throws {
        let tokens = launch()
        let (paused, resumed) = (UUID(), UUID())
        server.set { $0.oneTokenHoldsTheDay = true }
        let first = try await tokens.token(for: .meeting(.microphone), session: "s", stream: paused)
        let after = Task { try await tokens.token(for: .meeting(.microphone), session: "s", stream: resumed) }
        try await Task.sleep(for: .milliseconds(100))
        await tokens.closed(first.tokenId, seconds: 60, session: "s")
        try await Task.sleep(for: .milliseconds(300))
        #expect(server.state.withLock(\.minted) == 1)
        let last = try await tokens.token(for: .meeting(.microphone), session: "s", stream: paused)
        await tokens.closed(last.tokenId, seconds: 5, session: "s")
        await tokens.leave(paused)
        _ = try await after.value
    }

    @Test("A stream whose socket is open makes nobody wait when the day has room for both")
    func openSocketHoldsNoOne() async throws {
        let tokens = launch(turnLimit: .seconds(30))
        _ = try await tokens.token(for: .meeting(.microphone), session: "s", stream: UUID())
        let asked = ContinuousClock.now
        _ = try await tokens.token(for: .meeting(.microphone), session: "s", stream: UUID())
        #expect(asked.duration(to: .now) < .seconds(5))
    }

    @Test("A refusal decided before our token was given back is not final, even if it arrives after")
    func refusalOvertaken() async throws {
        let tokens = launch()
        server.set { $0.oneTokenHoldsTheDay = true; $0.refusalDelay = .milliseconds(150) }
        let first = try await tokens.token(for: .meeting(.system), session: "s")
        let next = Task { try await tokens.token(for: .meeting(.system), session: "s") }
        try await Task.sleep(for: .milliseconds(40))
        await tokens.closed(first.tokenId, seconds: 60, session: "s")
        #expect(try await next.value.tokenId != first.tokenId)
    }

    @Test("A request cancelled while it waits its turn does not hold the next one")
    func cancelledInLine() async throws {
        let tokens = launch()
        server.set { $0.oneTokenHoldsTheDay = true }
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        let waiting = (0..<2).map { _ in Task { try await tokens.token(for: .meeting(.microphone), session: "s") } }
        try await Task.sleep(for: .milliseconds(60))
        waiting.forEach { $0.cancel() }
        for request in waiting {
            let refusal = await #expect(throws: SouffleAPIError.self) { try await request.value }
            #expect(refusal?.mayPassOnRetry == true)
        }
        await tokens.closed(first.tokenId, seconds: 60, session: "s")
        _ = try await tokens.token(for: .meeting(.microphone), session: "s")
    }

    @Test("The limit of the day is final only when no token of ours still counts", arguments: [true, false])
    func limitStillHeld(reportFails: Bool) async throws {
        let tokens = launch(releaseLimit: .milliseconds(50))
        server.set { $0.oneTokenHoldsTheDay = true }
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        if reportFails {
            server.set { $0.reportFailure = .internal }
            await tokens.closed(first.tokenId, seconds: 60, session: "s")
        }
        let refusal = await #expect(throws: SouffleAPIError.self) {
            try await tokens.token(for: .meeting(.microphone), session: "s")
        }
        #expect(refusal?.mayPassOnRetry == true)
    }

    @Test("A day really used up is said at once")
    func limitReached() async {
        let tokens = launch()
        server.set { $0.mintFailure = .dailyLimitReached }
        await #expect(throws: SouffleAPIError.dailyLimitReached) { try await tokens.token(for: .dictation, session: "s") }
        #expect(server.calls == ["mint"])
        #expect(disk.content.isEmpty)
    }

    @Test("A socket closed while another is being reported is reported with its last seconds")
    func lastSeconds() async throws {
        let tokens = launch()
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        let second = try await tokens.token(for: .meeting(.system), session: "s")
        await tokens.progressed(first.tokenId, seconds: 30)
        await tokens.progressed(second.tokenId, seconds: 30)
        server.set { $0.reportDelay = .milliseconds(60) }
        await tokens.closed(first.tokenId, seconds: 59, session: "s")
        try await Task.sleep(for: .milliseconds(20))
        await tokens.closed(second.tokenId, seconds: 59, session: "s")
        await tokens.reportPending(session: "s")
        #expect(server.reports == [first.tokenId: 59, second.tokenId: 59])
    }

    @Test("Closing two sockets at once reports both")
    func together() async throws {
        let tokens = launch()
        let first = try await tokens.token(for: .meeting(.microphone), session: "s")
        let second = try await tokens.token(for: .meeting(.system), session: "s")
        async let one: Void = tokens.closed(first.tokenId, seconds: 60, session: "s")
        async let two: Void = tokens.closed(second.tokenId, seconds: 61, session: "s")
        _ = await (one, two)
        _ = try await tokens.token(for: .dictation, session: "s")
        #expect(server.reports == [first.tokenId: 60, second.tokenId: 61])
    }
}

@Suite("TranscriptionToken")
struct TranscriptionTokenTests {
    @Test("The answer of the server is read")
    func decodes() throws {
        let id = UUID()
        let token = try SouffleAPIRequest.decode(TranscriptionToken.self, from: Data(
            #"{"token_id":"\#(id)","token":"sutkn_1","expires_at":"2026-12-13T10:15:00.5Z","max_seconds":600,"settings":[["model_id","m"]]}"#.utf8))
        #expect(token == TranscriptionToken(tokenId: id, token: "sutkn_1", maxSeconds: 600, settings: [.init(name: "model_id", value: "m")]))
    }

    @Test("Without readable settings, the whole answer is unreadable", arguments: [
        "", #","settings":null"#, #","settings":{"model_id":"m"}"#, #","settings":[["model_id"]]"#,
        #","settings":[["model_id","m","x"]]"#, #","settings":[["model_id",3]]"#,
    ])
    func unreadable(settings: String) {
        #expect(throws: DecodingError.self) {
            try SouffleAPIRequest.decode(TranscriptionToken.self, from: Data(
                #"{"token_id":"\#(UUID())","token":"sutkn_1","max_seconds":600\#(settings)}"#.utf8))
        }
    }

    @Test("The requests carry what the server expects")
    func encodes() throws {
        let id = UUID()
        let names = [TranscriptionNeeds.dictation, .meeting(.microphone), .meeting(.system)]
            .map { TranscriptionTokenRequest($0, tokenId: id).purpose }
        #expect(names == ["dictation", "meeting_mic", "meeting_system"])
        func sent(_ needs: TranscriptionNeeds) throws -> String {
            String(decoding: try SouffleAPIRequest.encode(TranscriptionTokenRequest(needs, tokenId: id)), as: UTF8.self)
        }
        #expect(try sent(.init(purpose: .dictation, language: "fr", removesFillers: true))
            == #"{"language":"fr","purpose":"dictation","removes_fillers":true,"token_id":"\#(id)"}"#)
        #expect(try sent(.dictation) == #"{"purpose":"dictation","removes_fillers":false,"token_id":"\#(id)"}"#, "found by ElevenLabs")
        let body = try SouffleAPIRequest.encode(TranscriptionUsage(tokenId: id, seconds: 2.5))
        #expect(String(decoding: body, as: UTF8.self) == #"{"seconds":2.5,"token_id":"\#(id)"}"#)
    }

    @Test("A dictation ends a few seconds before its token does, so that nothing said is lost")
    func endsBeforeTheCap() {
        #expect(TranscriptionToken(tokenId: UUID(), token: "", maxSeconds: 600, settings: []).dictationLimit == .seconds(595))
        #expect(TranscriptionToken(tokenId: UUID(), token: "", maxSeconds: 4, settings: []).dictationLimit == .seconds(2))
    }

    @Test("A socket that lived as long as allowed was closed by its token; one that fell at once was not")
    func cap() {
        let token = TranscriptionToken(tokenId: UUID(), token: "", maxSeconds: 600, settings: [])
        #expect(token.wasUsedUp(after: .seconds(599)))
        #expect(!token.wasUsedUp(after: .seconds(300)))
        let last = TranscriptionToken(tokenId: UUID(), token: "", maxSeconds: 1, settings: [])
        #expect(!last.wasUsedUp(after: .milliseconds(50)))
    }
}

@Suite("TranscriptionError")
struct TranscriptionErrorTests {
    private let own = ServiceAccess.ownKeys(transcription: "sk", anthropic: "sk-ant")
    private let session = ServiceAccess.souffle(session: "s")

    @Test("With own keys, a refusal names the ElevenLabs key or quota")
    func ownKeys() {
        #expect(TranscriptionError(.keyRejected, access: own).errorDescription == "Clé ElevenLabs refusée")
        #expect(TranscriptionError(.quotaReached, access: own).errorDescription == "Quota ElevenLabs atteint")
        #expect(TranscriptionError.connection(status: 401, access: own) == .keyRejected)
        #expect(TranscriptionError.connection(status: nil, access: own) == .connectionRefused(status: nil))
    }

    @Test("Through Souffle, the user has no ElevenLabs key to fix: the service is unavailable")
    func throughSouffle() {
        for error in [TranscriptionError(.keyRejected, access: session), TranscriptionError(.quotaReached, access: session),
                      .connection(status: 401, access: session)] {
            #expect(error == .souffle(.upstreamUnavailable))
            #expect(error.errorDescription?.contains("ElevenLabs") == false)
        }
        #expect(TranscriptionError.souffle(.offline).errorDescription == "Serveur Souffle injoignable")
    }

    @Test("Too many people at once is said as such, with or without own keys, and is worth another try")
    func busy() {
        for access in [own, session] {
            #expect(TranscriptionError(.busy, access: access) == .busy)
            #expect(TranscriptionError.connection(status: 429, access: access) == .busy)
        }
        #expect(TranscriptionError.busy.errorDescription == "Trop de monde, réessayez")
    }

    @Test("A dictation asks again three times, sooner than anyone would, then says it")
    func busyRetries() {
        #expect(TranscriptionError.busy.retryDelay(after: 0) == .milliseconds(400))
        #expect(TranscriptionError.busy.retryDelay(after: 2) == .milliseconds(1_600))
        #expect(TranscriptionError.busy.retryDelay(after: 3) == nil)
        #expect(TranscriptionError.quotaReached.retryDelay(after: 0) == nil)
        #expect(TranscriptionError.unexpectedClose.retryDelay(after: 0) == nil)
    }

    @Test("A meeting stops on what waiting cannot fix, and reconnects otherwise")
    func meeting() {
        for error in [TranscriptionError.keyRejected, .quotaReached, .souffle(.weeklyLimitReached), .souffle(.dailyLimitReached),
                      .souffle(.signedOut), .souffle(.upgradeRequired)] {
            #expect(error.endsTheMeeting, "\(error)")
        }
        for error in [TranscriptionError.busy, .unexpectedClose, .timedOut, .connectionRefused(status: 503), .souffle(.rateLimited),
                      .souffle(.offline), .souffle(.timeout), .souffle(.upstreamUnavailable)] {
            #expect(!error.endsTheMeeting, "\(error)")
        }
    }

    @Test("The refusal of the server is found again in what reaches the pill")
    func carried() {
        #expect(SouffleAPIError(in: TranscriptionError.souffle(.weeklyLimitReached)) == .weeklyLimitReached)
        #expect(SouffleAPIError(in: FormattingError.anthropic(.souffle(.signedOut))) == .signedOut)
        #expect(SouffleAPIError(in: TranscriptionError.timedOut) == nil)
        #expect(SouffleAPIError(in: FormattingError.declined) == nil)
    }
}
