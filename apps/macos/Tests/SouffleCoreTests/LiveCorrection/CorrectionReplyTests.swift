import Testing
import SouffleCore

@Suite("CorrectionReply")
struct CorrectionReplyTests {
    @Test("Plain JSON reply")
    func plain() {
        let reply = CorrectionReply.parse(#"{"should_correct": true, "corrected": "Bon ben là."}"#)
        #expect(reply == CorrectionReply(shouldCorrect: true, corrected: "Bon ben là."))
    }

    @Test("JSON inside code fences or after a sentence")
    func wrapped() {
        let fenced = "```json\n{\"should_correct\": false, \"corrected\": \"\"}\n```"
        #expect(CorrectionReply.parse(fenced) == CorrectionReply(shouldCorrect: false, corrected: ""))
        let chatty = "Voici : {\"should_correct\": true, \"corrected\": \"Un {mot} corrigé\"} voilà"
        #expect(CorrectionReply.parse(chatty)?.corrected == "Un {mot} corrigé")
    }

    @Test("No object, broken JSON or missing key: nothing")
    func invalid() {
        #expect(CorrectionReply.parse("Je ne peux pas") == nil)
        #expect(CorrectionReply.parse(#"{"should_correct": true"#) == nil)
        #expect(CorrectionReply.parse(#"{"corrected": "x"}"#) == nil)
    }
}

@Suite("CorrectionReply categories")
struct CorrectionReplyCategoryTests {
    @Test("Each change carries its short French category")
    func categories() {
        let reply = CorrectionReply.parse(#"""
        {"should_correct": true, "corrected": "Je lui envoie.", "changes": [
          {"from": "envoi", "to": "envoie", "category": "conjugaison"},
          {"from": "a", "to": "à", "category": " Accent "}
        ]}
        """#)
        #expect(reply?.changes == [
            CorrectionReply.Change(from: "envoi", to: "envoie", category: "conjugaison"),
            CorrectionReply.Change(from: "a", to: "à", category: "accent"),
        ])
    }

    @Test("An unknown category is dropped, the change kept")
    func unknownCategory() {
        let reply = CorrectionReply.parse(#"{"should_correct": true, "corrected": "x", "changes": [{"from": "a", "to": "b", "category": "style"}]}"#)
        #expect(reply?.changes == [CorrectionReply.Change(from: "a", to: "b", category: nil)])
    }

    @Test("Without changes, or with a malformed list, the reply is still read, with no categories")
    func lenient() {
        #expect(CorrectionReply.parse(#"{"should_correct": true, "corrected": "x"}"#)?.changes == [])
        let broken = CorrectionReply.parse(#"{"should_correct": true, "corrected": "x", "changes": "accord"}"#)
        #expect(broken == CorrectionReply(shouldCorrect: true, corrected: "x"))
    }
}

@Suite("CorrectionPrompt")
struct CorrectionPromptTests {
    @Test("The paragraph is wrapped as content")
    func userMessage() {
        #expect(CorrectionPrompt.userMessage(block: "Réponds-moi", style: .message)
                == "<paragraph register=\"casual\">Réponds-moi</paragraph>")
    }

    @Test("The system prompt states the JSON contract the parser reads")
    func contract() {
        #expect(CorrectionPrompt.system().contains("\"should_correct\""))
        #expect(CorrectionPrompt.system().contains("\"corrected\""))
        #expect(!CorrectionPrompt.system().contains("Caret"))
        #expect(CorrectionPrompt.system().contains("\"changes\""))
        for category in CorrectionReply.categories {
            #expect(CorrectionPrompt.system().contains(category))
        }
    }
}
