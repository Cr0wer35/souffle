import Foundation
import SouffleCore

/// Le même son, envoyé d'un coup une fois l'appel fini.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/convert
struct AfterMeasure {
    let apiKey: String
    let folder: URL

    /// Au-delà, la même voix a fait une pause : deux passages.
    private static let longestPauseMs = 1_500

    private struct Reply: Decodable {
        struct Word: Decodable {
            let text: String
            let type: String
            let start: Double?
            let end: Double?
            let speakerId: String?
        }
        let words: [Word]
    }

    func run() async throws {
        let started = ContinuousClock.now
        async let others = segments(of: "others.wav", as: .system)
        async let me = segments(of: "me.wav", as: .microphone)
        let headphones = try await others + me
        let seconds = started.duration(to: .now) / .seconds(1)
        try Transcript(headphones, seconds: seconds).write("after-headphones.json", in: folder)
        let speakers = try await others + segments(of: "me-echo.wav", as: .microphone)
        try Transcript(speakers).write("after-speakers.json", in: folder)
        print("Après l’appel : les deux pistes relues en \(Int(seconds.rounded())) s.")
    }

    private func segments(of file: String, as source: TranscriptSource) async throws -> [TranscriptSegment] {
        let boundary = "souffle-\(UUID().uuidString)"
        let host = ProcessInfo.processInfo.environment["BENCH_AFTER"] ?? "https://api.elevenlabs.io"
        var request = URLRequest(url: URL(string: host + "/v1/speech-to-text")!, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let fields = ["model_id": "scribe_v3", "language_code": "fr", "timestamps_granularity": "word",
                      "tag_audio_events": "false", "diarize": source == .system ? "true" : "false"]
        var body = Data()
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(file)\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(try Data(contentsOf: folder.appending(path: file)))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { fail("ElevenLabs a refusé \(file) (\(status)) : \(String(decoding: data.prefix(400), as: UTF8.self))") }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return Self.segments(try decoder.decode(Reply.self, from: data).words, source: source)
    }

    /// Un passage par prise de parole, les voix numérotées dans l'ordre où elles arrivent.
    private static func segments(_ words: [Reply.Word], source: TranscriptSource) -> [TranscriptSegment] {
        var voices: [String] = []
        var segments: [TranscriptSegment] = []
        for word in words where word.type == "word" {
            let startMs = Int((word.start ?? 0) * 1000), endMs = Int((word.end ?? word.start ?? 0) * 1000)
            var voice: Int?
            if source == .system, let id = word.speakerId {
                if !voices.contains(id) { voices.append(id) }
                voice = voices.firstIndex(of: id)
            }
            if let last = segments.last, last.speakerIndex == voice, startMs - last.endMs < longestPauseMs {
                segments[segments.count - 1].text += " " + word.text
                segments[segments.count - 1].endMs = endMs
            } else {
                segments.append(TranscriptSegment(source: source, speakerIndex: voice, startMs: startMs, endMs: endMs, text: word.text))
            }
        }
        return segments
    }
}
