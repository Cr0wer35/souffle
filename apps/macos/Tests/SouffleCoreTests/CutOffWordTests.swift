import SouffleCore
import Testing

/// Relâcher la touche au milieu du dernier mot : ElevenLabs le note avec un tiret (« 20- »). Mathis, 2026-12-12.
struct CutOffWordTests {
    @Test(arguments: [
        ("Je viens de merge la 20-", "Je viens de merge la 20"),
        ("on se voit demain-", "on se voit demain"),
        ("on se voit demain -", "on se voit demain"),
        ("on se voit demain —", "on se voit demain"),
        ("on se voit demain–", "on se voit demain"),
        ("c'est vrai-  ", "c'est vrai"),
    ])
    func dropsTheDashOfAWordCutAtTheEnd(transcript: String, expected: String) {
        #expect(CutOffWord.trimmed(transcript) == expected)
    }

    @Test(arguments: [
        "un mot composé, peut-être",
        "le score est de 3-2",
        "au milieu - d'une phrase",
        "-",
        "",
    ])
    func leavesEverythingElse(transcript: String) {
        #expect(CutOffWord.trimmed(transcript) == transcript)
    }
}
