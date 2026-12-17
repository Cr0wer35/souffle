import SouffleCore
import Testing

/// Ce qui part chez Claude pour une dictée. Le banc (`scripts/dictation-bench`) juge les réponses ; ici, seulement la forme.
@Suite("DictationPrompt")
struct DictationPromptTests {
    private let field = DictationPrompt.Field(appName: "Mail", bundleID: "com.apple.mail", before: "Bonjour ", selected: "Claire", after: ",")

    @Test("The message carries the app, the style and its tone, the words kept as they are, and the field around the cursor")
    func message() {
        let message = DictationPrompt.message(transcript: "le programme", field: field, style: .mail, tone: .formal,
                                              dictionary: ["Souffle", "Axum"], snippetTriggers: ["mon adresse", "mon lien"])
        #expect(message == """
        <app name="Mail" bundle_id="com.apple.mail" />
        <style>\(AppStyle.mail.instruction) \(Tone.formal.instruction)</style>
        <dictionary>Souffle, Axum</dictionary>
        <snippet_triggers>mon adresse | mon lien</snippet_triggers>
        <text_before_cursor>Bonjour </text_before_cursor>
        <selected_text>Claire</selected_text>
        <text_after_cursor>,</text_after_cursor>
        <transcript>le programme</transcript>
        """)
    }

    @Test("A command carries the instruction, and no shortcut")
    func command() {
        let message = DictationPrompt.commandMessage(instruction: "plus court", field: .init(appName: nil, bundleID: nil), style: .neutral,
                                                     tone: nil, dictionary: [])
        #expect(message.hasPrefix("<app name=\"unknown\" bundle_id=\"unknown\" />\n<style>\(AppStyle.neutral.instruction)</style>"))
        #expect(message.hasSuffix("<instruction>plus court</instruction>"))
        #expect(!message.contains("snippet_triggers"))
    }

    @Test("Only text that can be rewritten adds the exception about a selection")
    func selection() {
        #expect(!DictationPrompt.system(overSelection: false).contains("[REWRITE]"))
        #expect(DictationPrompt.system(overSelection: true) == DictationPrompt.system(overSelection: false) + "\n\n" + SelectionDictation.prompt)
    }
}
