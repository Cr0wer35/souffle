import Foundation
import SouffleCore

/// `TranscriptBench live|after <dossier>` : transcrit `others.wav`, `me.wav` et `me-echo.wav`, et écrit un fichier par
/// façon de tenir l'appel (`live-headphones.json`, `live-speakers.json`, et les mêmes `after-…`).
struct Transcript: Encodable {
    var segments: [TranscriptSegment]
    /// Ce que l'app montre : les répétitions des autres retirées du micro.
    var shown: [TranscriptSegment]
    /// Le temps d'attendre le texte, pour la relecture après l'appel.
    var seconds: Double?

    init(_ segments: [TranscriptSegment], seconds: Double? = nil) {
        (self.segments, self.seconds) = (segments, seconds)
        shown = EchoFilter.withoutEcho(segments)
    }

    func write(_ name: String, in folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appending(path: name))
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
guard arguments.count == 3 else { fail("usage: TranscriptBench live|after|fake <folder>") }
let folder = URL(fileURLWithPath: arguments[2])
let key = ProcessInfo.processInfo.environment["ELEVENLABS_API_KEY"] ?? ""

do {
    switch arguments[1] {
    case "live": try await LiveMeasure(apiKey: key, folder: folder).run()
    case "after": try await AfterMeasure(apiKey: key, folder: folder).run()
    case "fake": // `check.py` l'arrête
        try FakeScribe.shared.listen(on: UInt16(ProcessInfo.processInfo.environment["BENCH_PORT"]!)!)
        try await Task.sleep(for: .seconds(3600))
    default: fail("unknown mode")
    }
} catch {
    fail("Mesure arrêtée : \(error.localizedDescription)")
}
