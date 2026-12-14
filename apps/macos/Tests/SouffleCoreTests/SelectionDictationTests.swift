import SouffleCore
import Testing

/// Dicter sur un texte sélectionné : une consigne le réécrit, le reste le remplace comme une dictée.
@Suite("SelectionDictation")
struct SelectionDictationTests {
    @Test("Nothing selected, or only spaces: an ordinary dictation")
    func nothingSelected() {
        #expect(!SelectionDictation.applies(selectedText: "", bundleID: "com.apple.mail", isWeb: false))
        #expect(!SelectionDictation.applies(selectedText: " \n", bundleID: "com.apple.mail", isWeb: false))
    }

    @Test("Text selected in a field can be rewritten")
    func selected() {
        #expect(SelectionDictation.applies(selectedText: "salut", bundleID: "com.apple.mail", isWeb: false))
        #expect(SelectionDictation.applies(selectedText: "salut", bundleID: nil, isWeb: true))
    }

    @Test("A terminal's selection is its output: nothing pasted would replace it, unless it is a web field of the app")
    func terminals() {
        #expect(!SelectionDictation.applies(selectedText: "ls", bundleID: "com.apple.Terminal", isWeb: false))
        #expect(SelectionDictation.applies(selectedText: "salut", bundleID: "com.stablyai.orca", isWeb: true))
    }

    @Test("The marker tells a rewrite from a dictation, and is never pasted")
    func reply() {
        #expect(SelectionDictation.Reply("[REWRITE]\nBonjour Madame,\n\nMerci.") == .rewrite("Bonjour Madame,\n\nMerci."))
        #expect(SelectionDictation.Reply(" [REWRITE] Bonjour") == .rewrite("Bonjour"))
        #expect(SelectionDictation.Reply("À demain.") == .dictation("À demain."))
        #expect(SelectionDictation.Reply("Le mot [REWRITE] au milieu") == .dictation("Le mot [REWRITE] au milieu"))
    }

    @Test("A rewrite with nothing in it would erase the selection: refused")
    func emptyRewrite() {
        #expect(SelectionDictation.Reply("[REWRITE]\n") == nil)
    }
}
