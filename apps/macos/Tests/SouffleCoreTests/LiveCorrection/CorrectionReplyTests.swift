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

@Suite("CorrectionPrompt")
struct CorrectionPromptTests {
    @Test("The paragraph is wrapped as content")
    func userMessage() {
        #expect(CorrectionPrompt.userMessage(block: "Réponds-moi") == "<paragraph>Réponds-moi</paragraph>")
    }

    @Test("The system prompt states the JSON contract the parser reads")
    func contract() {
        #expect(CorrectionPrompt.system.contains("\"should_correct\""))
        #expect(CorrectionPrompt.system.contains("\"corrected\""))
        #expect(!CorrectionPrompt.system.contains("Caret"))
    }
}
