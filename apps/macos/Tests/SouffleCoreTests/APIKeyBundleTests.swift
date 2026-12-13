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

@Suite("APIKeyBundle session")
struct APIKeyBundleSessionTests {
    private let ownKeyNames = ["elevenlabs-api-key", "anthropic-api-key"]

    @Test("A bundle written before accounts still decodes, keeps both keys and has no session")
    func oldBundle() {
        let bundle = APIKeyBundle(data: Data(#"{"anthropic-api-key":"sk-ant-x","elevenlabs-api-key":"sk_eleven"}"#.utf8))
        #expect(bundle?["elevenlabs-api-key"] == "sk_eleven")
        #expect(bundle?["anthropic-api-key"] == "sk-ant-x")
        #expect(bundle?.session == nil)
        #expect(bundle?.hasValues(for: ownKeyNames) == true)
    }

    @Test("Writing or clearing the session never drops a key")
    func sessionKeepsKeys() {
        let keys = APIKeyBundle(keys: ["elevenlabs-api-key": "sk_eleven", "anthropic-api-key": "sk-ant-x"])
        let signedIn = keys.settingSession("session-token")
        #expect(signedIn.session == "session-token")
        #expect(signedIn["elevenlabs-api-key"] == "sk_eleven")
        #expect(signedIn["anthropic-api-key"] == "sk-ant-x")
        let decoded = APIKeyBundle(data: signedIn.data)
        #expect(decoded == signedIn)
        let signedOut = signedIn.settingSession(nil)
        #expect(signedOut == keys)
    }

    @Test("A session alone does not make the own keys complete")
    func sessionIsNotAKey() {
        let bundle = APIKeyBundle().settingSession("session-token")
        #expect(bundle.hasValues(for: ownKeyNames) == false)
        #expect(!ownKeyNames.contains(APIKeyBundle.sessionName))
        let oneKey = bundle.setting("sk_eleven", for: "elevenlabs-api-key")
        #expect(oneKey.hasValues(for: ownKeyNames) == false)
        #expect(oneKey.setting("sk-ant-x", for: "anthropic-api-key").hasValues(for: ownKeyNames))
    }
}
