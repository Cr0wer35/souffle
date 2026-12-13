import Foundation
import Testing
@testable import SouffleCore

@Suite("ElevenLabsRequest")
struct ElevenLabsRequestTests {
    private static let base = "wss://api.elevenlabs.io/v1/speech-to-text/realtime?model_id=scribe_v3_live&audio_format=pcm_16000"

    /// L'URL de la dictée telle qu'elle partait avant le partage avec les réunions : rien ne doit en changer.
    @Test func dictationURLIsUnchanged() {
        let request = ElevenLabsRequest(purpose: .dictation, languageCode: "fr", keyterms: ["C++", "Souffle"], removesFillers: true)
        #expect(request.url.absoluteString == Self.base + "&language_code=fr&keyterms=C%2B%2B&keyterms=Souffle&no_verbatim=true")
    }

    @Test func dictationWithAutomaticLanguageAndNoOptions() {
        let request = ElevenLabsRequest(purpose: .dictation, languageCode: nil)
        #expect(request.url.absoluteString == Self.base)
    }

    @Test func meetingMicrophoneIsSplitByVoiceWithTimedWords() {
        let request = ElevenLabsRequest(purpose: .meeting(.microphone), languageCode: "fr", keyterms: ["Souffle"])
        #expect(request.url.absoluteString == Self.base + "&language_code=fr&keyterms=Souffle&commit_strategy=vad&include_timestamps=true")
    }

    @Test func meetingSystemAudioIsSplitByVoiceWithSpeakers() {
        let request = ElevenLabsRequest(purpose: .meeting(.system), languageCode: "fr")
        #expect(request.url.absoluteString == Self.base + "&language_code=fr&commit_strategy=vad&diarize=true")
    }

    @Test func keyGoesInTheHeaderNotTheURL() {
        let request = ElevenLabsRequest(purpose: .dictation, languageCode: "fr").urlRequest(apiKey: "sk_test")
        #expect(request.value(forHTTPHeaderField: "xi-api-key") == "sk_test")
        #expect(request.url?.absoluteString.contains("sk_test") == false)
    }

    @Test func tokenGoesInTheURLWithoutAnyKey() {
        let request = ElevenLabsRequest(purpose: .dictation, languageCode: "fr", keyterms: ["C++"]).urlRequest(token: "a+b")
        #expect(request.url?.absoluteString == Self.base + "&language_code=fr&keyterms=C%2B%2B&token=a%2Bb")
        #expect(request.value(forHTTPHeaderField: "xi-api-key") == nil)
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
