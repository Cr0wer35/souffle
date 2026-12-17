import Foundation
import Testing
@testable import SouffleCore

@Suite("ElevenLabsRequest")
struct ElevenLabsRequestTests {
    private static let address = "wss://api.elevenlabs.io/v1/speech-to-text/realtime"

    /// La réponse du serveur, lue comme l'app la lit.
    private func token(_ settings: String, token: String = "single-use") throws -> TranscriptionToken {
        try SouffleAPIRequest.decode(TranscriptionToken.self, from: Data(
            #"{"token_id":"\#(UUID())","token":"\#(token)","max_seconds":600,"settings":\#(settings)}"#.utf8))
    }

    @Test("The address is the settings as given, in their order, then the words of the dictionary and the token")
    func address() throws {
        let given = try token(#"[["model_id","another_model"],["no_verbatim","true"]]"#, token: "a+b")
        let request = ElevenLabsRequest.urlRequest(token: given, keyterms: ["C++", "Souffle"])
        #expect(request.url?.absoluteString
            == Self.address + "?model_id=another_model&no_verbatim=true&keyterms=C%2B%2B&keyterms=Souffle&token=a%2Bb")
        #expect(request.allHTTPHeaderFields?.isEmpty != false, "no key goes with it")
    }

    @Test("A setting changes neither the host nor the path, whatever it says")
    func hostStays() throws {
        let given = try token(#"[["host","evil.example"],["x&y=","@evil.example/#?"]]"#)
        let url = try #require(ElevenLabsRequest.urlRequest(token: given, keyterms: []).url)
        #expect(url.absoluteString.hasPrefix(Self.address + "?host=evil.example&"))
        #expect(url.host() == "api.elevenlabs.io")
        #expect(url.fragment() == nil)
    }

    /// Ce que l'app envoyait quand elle choisissait elle-même : mêmes réglages, seul leur ordre bouge avec les mots du dictionnaire.
    @Test("With the server's settings, ElevenLabs is asked what the app asked by itself")
    func sameAsBefore() throws {
        struct Case: Decodable {
            let purpose: String
            let language: String?
            let removesFillers: Bool
            let settings: [[String]]
        }
        let file = URL(filePath: #filePath).appending(path: "../../../../../../server/fixtures/scribe_session/cases.json").standardized
        let cases = try SouffleAPIRequest.decode([Case].self, from: Data(contentsOf: file))
        let before = [
            "dictation": "model_id=scribe_v3_live&audio_format=pcm_16000&language_code=fr&keyterms=Souffle&no_verbatim=true",
            "meeting_mic": "model_id=scribe_v3_live&audio_format=pcm_16000&language_code=fr&keyterms=Souffle&commit_strategy=vad&include_timestamps=true",
            "meeting_system": "model_id=scribe_v3_live&audio_format=pcm_16000&language_code=fr&keyterms=Souffle&commit_strategy=vad&diarize=true",
        ]
        for (purpose, query) in before {
            let wanted = try #require(cases.first {
                $0.purpose == purpose && $0.language == "fr" && $0.removesFillers == (purpose == "dictation")
            })
            let given = try token(String(decoding: JSONEncoder().encode(wanted.settings), as: UTF8.self))
            let sent = try #require(ElevenLabsRequest.urlRequest(token: given, keyterms: ["Souffle"]).url?.query())
            #expect(Set(sent.split(separator: "&")) == Set((query + "&token=single-use").split(separator: "&")))
        }
    }

    @Test func audioMessageCarriesTheChunkAndTheCommitFlag() throws {
        let message = ElevenLabsRequest.audioMessage(Data([1, 2, 3]), commit: true)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any])
        #expect(object["message_type"] as? String == "input_audio_chunk")
        #expect(object["audio_base_64"] as? String == "AQID")
        #expect(object["commit"] as? Bool == true)
        #expect(object["sample_rate"] as? Int == 16_000)
    }
}
