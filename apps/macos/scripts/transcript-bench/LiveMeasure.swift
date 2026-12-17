import Foundation
import SouffleCore

/// La transcription d'aujourd'hui, par le code de l'app : le son part au rythme où il serait capté.
@MainActor
struct LiveMeasure {
    let apiKey: String
    let folder: URL

    private static let chunkMs = 100

    func run() async throws {
        // Aucun serveur de Souffle ici : chaque jeton vient d'ElevenLabs, avec la clé tapée. La session n'est lue par personne.
        let tokens = TranscriptionTokens(server: OwnKeyTokens(apiKey: apiKey), saved: [:]) { _ in }
        let connector = ScribeConnector(access: .souffle(session: "bench"), tokens: tokens)
        let session = ScribeLiveSession(connector: connector, languageCode: "fr", keyterms: [])
        async let others = outputs(of: "others.wav", as: .system, by: session)
        async let me = outputs(of: "me.wav", as: .microphone, by: session)
        async let meEcho = outputs(of: "me-echo.wav", as: .microphone, by: session)
        let (heard, headphones, speakers) = try await (others, me, meEcho)
        try Self.assemble(others: heard, me: headphones).write("live-headphones.json", in: folder)
        try Self.assemble(others: heard, me: speakers).write("live-speakers.json", in: folder)
    }

    private func outputs(of file: String, as source: TranscriptSource, by session: ScribeLiveSession) async throws -> [TranscriberOutput] {
        let pcm = try Sound.pcm(folder.appending(path: file))
        let (audio, feed) = AsyncStream<Data>.makeStream()
        let bytes = Self.chunkMs * ReplayBuffer.bytesPerMillisecond
        let feeding = Task.detached {
            let start = ContinuousClock.now
            for (index, offset) in stride(from: 0, to: pcm.count, by: bytes).enumerated() {
                try? await Task.sleep(until: start + .milliseconds(index * Self.chunkMs))
                feed.yield(pcm.subdata(in: offset..<min(offset + bytes, pcm.count)))
            }
            feed.finish()
        }
        defer { feeding.cancel() }
        var outputs: [TranscriberOutput] = []
        for try await output in session.outputs(audio: audio, source: source) {
            if case .connectionLost = output { print("  \(file) : coupure, la session est rouverte") }
            outputs.append(output)
        }
        return outputs
    }

    private static func assemble(others: [TranscriberOutput], me: [TranscriberOutput]) -> Transcript {
        var assembler = TranscriptAssembler()
        for (source, outputs) in [(TranscriptSource.system, others), (.microphone, me)] {
            assembler.sessionStarts(atMs: 0, from: source, in: 0)
            assembler.captureStarted(atMs: 0, from: source, in: 0)
            for output in outputs { assembler.apply(output, from: source, in: 0) }
        }
        return Transcript(assembler.segments)
    }
}
