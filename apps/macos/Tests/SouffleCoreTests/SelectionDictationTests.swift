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

    /// L'app ne dit pas ce qui y est sélectionné : on ne copie la sélection que pour une phrase qui a l'air d'une consigne.
    @Test("A short sentence that starts by asking for a change sounds like an instruction", arguments: [
        "Améliore ce texte", "Remets bien en forme.", "Euh, remets-le en forme", "Corrige les fautes", "Plus court",
        "Est-ce que tu peux reformuler ce texte\u{00A0}?", "Rends-le plus formel", "Traduis en anglais", "Make it shorter",
    ])
    func instruction(said: String) {
        #expect(SelectionDictation.soundsLikeInstruction(said))
    }

    @Test("An ordinary sentence, or a long one, does not", arguments: [
        "Bonjour Claire, je vous envoie le compte rendu demain", "Je corrige les fautes et je te renvoie ça", "", "Merci\u{00A0}!",
        "Corrige avec Karim la liste des invités avant mercredi, puis envoie-la à Nadia pour qu’elle réserve la salle et le traiteur",
    ])
    func sentence(said: String) {
        #expect(!SelectionDictation.soundsLikeInstruction(said))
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

    @Test("Mise en forme refusée : une consigne ne s’écrit pas à la place du texte sélectionné, une dictée si")
    func refusedFormattingKeepsTheSelection() {
        #expect(!SelectionDictation.pastesAsSpoken("Améliore ce texte.", over: true))
        #expect(!SelectionDictation.pastesAsSpoken("Est-ce que tu peux raccourcir ?", over: true))
        #expect(SelectionDictation.pastesAsSpoken("On se voit jeudi matin.", over: true))
        #expect(SelectionDictation.pastesAsSpoken("Améliore ce texte.", over: false))
    }

    @Test("The line that says what was decided is never pasted")
    func decisionIsNotPasted() {
        #expect(SelectionDictation.Reply("[DICTATION]\nOn se voit jeudi.") == .dictation("On se voit jeudi."))
        #expect(SelectionDictation.Reply("[DICTATION] On se voit jeudi.") == .dictation("On se voit jeudi."))
        #expect(SelectionDictation.Reply("On se voit jeudi.") == .dictation("On se voit jeudi."))
        #expect(SelectionDictation.Reply("[DICTATION]") == nil)
    }
}
