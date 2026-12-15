import Foundation
import SouffleCore
import Testing

@Suite("Feedback")
struct FeedbackTests {
    @Test("The server gets the kind, the trimmed message and the two versions, nothing else")
    func body() throws {
        let feedback = Feedback(kind: .bug, message: "  La majuscule disparaît.\n", appVersion: "0.3.0", osVersion: "27.0.1")
        let json = try JSONSerialization.jsonObject(with: SouffleAPIRequest.encode(feedback)) as? [String: String]
        #expect(json == ["kind": "bug", "message": "La majuscule disparaît.", "app_version": "0.3.0", "os_version": "27.0.1"])
    }

    @Test("Empty or over 2,000 characters does not leave, counted as the server counts", arguments: [
        ("   \n", false), ("a", true), (String(repeating: "é", count: 2000), true), (String(repeating: "é", count: 2001), false),
        // Un drapeau se lit comme un caractère, mais le serveur en compte deux.
        (String(repeating: "🇫🇷", count: 1001), false),
    ])
    func length(message: String, fits: Bool) {
        #expect(Feedback(kind: .idea, message: message, appVersion: "1", osVersion: "1").canBeSent == fits)
    }

    @Test("A wrong dictation carries its texts, and no empty one")
    func dictation() throws {
        func json(_ feedback: Feedback) throws -> [String: String]? {
            try JSONSerialization.jsonObject(with: SouffleAPIRequest.encode(feedback)) as? [String: String]
        }
        let full = Feedback(heard: "chez Maëlle", written: "Chez ma elle.", expected: " Chez Maëlle. ", appVersion: "0.3.0", osVersion: "27.0")
        #expect(try json(full) == ["kind": "dictation", "heard": "chez Maëlle", "written": "Chez ma elle.", "expected": "Chez Maëlle.",
                                   "app_version": "0.3.0", "os_version": "27.0"])
        let old = Feedback(heard: nil, written: "Chez ma elle.", expected: " ", appVersion: "0.3.0", osVersion: "27.0")
        #expect(try json(old) == ["kind": "dictation", "written": "Chez ma elle.", "app_version": "0.3.0", "os_version": "27.0"])
        #expect(old.canBeSent)
        let long = Feedback(heard: String(repeating: "a", count: 20_001), written: "a", expected: "", appVersion: "1", osVersion: "1")
        #expect(!long.canBeSent)
    }

    @Test("Without an account, an address to answer is sent when given, and a wrong one stops the sending")
    func replyTo() throws {
        func json(_ feedback: Feedback) throws -> [String: String]? {
            try JSONSerialization.jsonObject(with: SouffleAPIRequest.encode(feedback)) as? [String: String]
        }
        let feedback = Feedback(kind: .idea, message: "Bonjour", appVersion: "0.3.0", osVersion: "27.0")
        #expect(try json(feedback.replying(to: "  ")) == ["kind": "idea", "message": "Bonjour", "app_version": "0.3.0", "os_version": "27.0"])
        let given = feedback.replying(to: " nadia@exemple.fr ")
        #expect(try json(given)?["reply_to"] == "nadia@exemple.fr")
        #expect(given.canBeSent)
        for wrong in ["nadia", "nadia@", "@exemple.fr", "nadia@exemple", "na dia@exemple.fr"] {
            #expect(!feedback.replying(to: wrong).canBeSent, "\(wrong)")
        }
    }
}
