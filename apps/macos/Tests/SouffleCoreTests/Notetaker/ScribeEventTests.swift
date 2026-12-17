import Foundation
import Testing
@testable import SouffleCore

/// Fixtures recopiées de la documentation ElevenLabs (realtime, diarisation). La forme des mots datés de
/// `committed_transcript_with_timestamps` est supposée identique à celle du batch : à confirmer en direct.
@Suite("ScribeEvent")
struct ScribeEventTests {
    private func decode(_ json: String) -> ScribeEvent {
        ScribeEventDecoder.decode(Data(json.utf8))
    }

    @Test func sessionAndPartial() {
        #expect(decode(#"{"message_type":"session_started","session_id":"x"}"#) == .sessionStarted)
        #expect(decode(#"{"message_type":"partial_transcript","text":"Bonj"}"#) == .partial(text: "Bonj"))
    }

    @Test func committedWithAndWithoutSegmentIndex() {
        #expect(decode(#"{"message_type":"committed_transcript","text":"Bonjour."}"#) == .committed(text: "Bonjour.", segmentIndex: nil))
        #expect(decode(#"{"message_type":"committed_transcript","segment_index":0,"text":"Hello."}"#) == .committed(text: "Hello.", segmentIndex: 0))
    }

    @Test func diarizedFromTheDocs() {
        let event = decode(#"{"message_type":"diarized_transcript","segment_index":0,"text":"Hello.","words":[{"text":"Hello.","speaker_id":"speaker_0"}]}"#)
        #expect(event == .diarized(segmentIndex: 0, text: "Hello.", words: [ScribeWord(text: "Hello.", speakerID: "speaker_0")]))
    }

    @Test func diarizedWithUnresolvedSpeakerAndTimes() {
        let event = decode(#"{"message_type":"diarized_transcript","segment_index":3,"text":"Oui","words":[{"text":"Oui","speaker_id":null,"start":1.25,"end":1.5,"type":"word"}]}"#)
        #expect(event == .diarized(segmentIndex: 3, text: "Oui", words: [ScribeWord(text: "Oui", speakerID: nil, startSeconds: 1.25, endSeconds: 1.5)]))
    }

    @Test func diarizedWithoutIndexIsIgnored() {
        #expect(decode(#"{"message_type":"diarized_transcript","text":"x","words":[]}"#) == .ignored)
    }

    @Test func timestampedWordsDropSpacing() {
        let event = decode(#"""
        {"message_type":"committed_transcript_with_timestamps","text":"On y va","language_code":"fr","words":[
          {"text":"On","start":0.0,"end":0.2,"type":"word"},{"text":" ","start":0.2,"end":0.25,"type":"spacing"},
          {"text":"y","start":0.25,"end":0.3,"type":"word"},{"text":"va","start":0.3,"end":0.6}]}
        """#)
        #expect(event == .committedWithTimestamps(text: "On y va", words: [
            ScribeWord(text: "On", startSeconds: 0.0, endSeconds: 0.2),
            ScribeWord(text: "y", startSeconds: 0.25, endSeconds: 0.3),
            ScribeWord(text: "va", startSeconds: 0.3, endSeconds: 0.6),
        ]))
    }

    @Test func failuresMatchTheDictationMapping() {
        #expect(decode(#"{"message_type":"auth_error","error":"bad key"}"#) == .failure(.keyRejected))
        #expect(decode(#"{"message_type":"quota_exceeded"}"#) == .failure(.quotaReached))
        for type in ["rate_limited", "queue_overflow", "resource_exhausted"] {
            #expect(decode(#"{"message_type":"\#(type)","error":"too many"}"#) == .failure(.busy), "\(type)")
        }
        #expect(decode(#"{"message_type":"input_error","error":"bad audio"}"#) == .failure(.server(type: "input_error", message: "bad audio")))
        #expect(decode(#"{"message_type":"session_time_limit_exceeded","message":"too long"}"#) == .failure(.server(type: "session_time_limit_exceeded", message: "too long")))
        #expect(decode(#"{"message_type":"unaccepted_terms"}"#) == .failure(.server(type: "unaccepted_terms", message: "unaccepted_terms")))
    }

    @Test func unknownOrUnreadableIsIgnored() {
        #expect(decode(#"{"message_type":"keyterms_updated"}"#) == .ignored)
        #expect(decode("not json") == .ignored)
        #expect(decode(#"{"text":"no type"}"#) == .ignored)
    }
}
