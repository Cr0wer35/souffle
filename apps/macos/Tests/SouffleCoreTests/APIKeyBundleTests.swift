import Foundation
import SouffleCore
import Testing

@Suite("APIKeyBundle")
struct APIKeyBundleTests {
    @Test("Both keys survive a round trip through the Keychain data")
    func roundTrip() {
        let bundle = APIKeyBundle().setting("sk_eleven", for: "elevenlabs-api-key").setting("sk-ant-x", for: "anthropic-api-key")
        let decoded = APIKeyBundle(data: bundle.data)
        #expect(decoded == bundle)
        #expect(decoded?["elevenlabs-api-key"] == "sk_eleven")
        #expect(decoded?["anthropic-api-key"] == "sk-ant-x")
    }

    @Test("An empty or blank value removes the key; values are trimmed")
    func emptyRemoves() {
        let bundle = APIKeyBundle(keys: ["anthropic-api-key": "sk-ant-x"])
        #expect(bundle.setting("  ", for: "anthropic-api-key")["anthropic-api-key"] == nil)
        #expect(bundle.setting(" sk-ant-y\n", for: "anthropic-api-key")["anthropic-api-key"] == "sk-ant-y")
    }

    @Test("Unreadable data is refused, never taken for an empty bundle")
    func unreadable() {
        #expect(APIKeyBundle(data: Data("not json".utf8)) == nil)
        #expect(APIKeyBundle(data: Data("[\"a\"]".utf8)) == nil)
    }

    @Test("Keys this version does not know are kept when another key changes")
    func unknownKept() {
        let bundle = APIKeyBundle(data: Data(#"{"future-key":"v","anthropic-api-key":"a"}"#.utf8))
        let changed = bundle?.setting("b", for: "anthropic-api-key")
        #expect(changed?["future-key"] == "v")
        #expect(changed?["anthropic-api-key"] == "b")
    }
}
