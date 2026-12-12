import Testing
@testable import SouffleCore

@Suite("APIKeyKind")
struct APIKeyKindTests {
    @Test func recognisesAnthropic() {
        #expect(APIKeyKind(recognizing: "sk-ant-api03-abc") == .anthropic)
    }

    @Test func recognisesElevenLabs() {
        #expect(APIKeyKind(recognizing: "sk_0123abcd") == .transcription)
    }

    @Test func trimsWhitespace() {
        #expect(APIKeyKind(recognizing: "  sk_0123abcd\n") == .transcription)
    }

    @Test(arguments: ["", "sk_", "sk-ant-", "hello", "pk_live_123", "SK_upper"])
    func rejectsOtherText(_ text: String) {
        #expect(APIKeyKind(recognizing: text) == nil)
    }
}
