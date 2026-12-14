import Testing
@testable import SouffleCore

/// Les textes et les positions viennent de mesures dans Chrome 2026-12-14, sur une page locale.
@Suite("From the pieces of a web page to the text of its field")
struct TextRunMapTests {
    private let mail = TextRunMap(value: "Bonjour Claire,\nje vous confirme le devis demain 👍🏽 ok\nCordialement",
                                  runs: ["Bonjour Claire,", "je vous ", "confirme", " le ", "devis", " demain 👍🏽 ok", "Cordialement"])

    @Test func eachPieceFindsItsPlace() throws {
        let mail = try #require(mail)
        #expect(mail.runs.map(\.lowerBound) == [0, 16, 24, 32, 36, 41, 57])
        #expect(TextRunMap(value: "Liste\n• deux", runs: ["Liste", "• ", "deux"])?.runs.last == 8..<12)
        #expect(TextRunMap(value: "voila \n\n je croit", runs: ["voila ", " je croit"])?.runs.last == 8..<17)
    }

    /// Un texte que les morceaux ne redonnent pas : jamais de position devinée.
    @Test func piecesThatDoNotGiveTheTextBackGiveNothing() {
        #expect(TextRunMap(value: "un deux trois", runs: ["un ", "trois"]) == nil)
        #expect(TextRunMap(value: "un deux", runs: ["un "]) == nil)
        #expect(TextRunMap(value: "un", runs: ["un", "un"]) == nil)
        #expect(TextRunMap(value: "un", runs: []) == nil)
        #expect(TextRunMap(value: "• deux", runs: ["deux"]) == nil)
    }

    @Test func aPlaceInTheFieldIsAPlaceInOnePiece() throws {
        let mail = try #require(mail)
        func local(_ range: Range<Int>) -> String { mail.local(range).map { "\($0.run):\($0.range)" } ?? "nil" }
        #expect(local(16..<18) == "1:0..<2")
        #expect(local(24..<32) == "2:0..<8")
        // Un mot à moitié en gras, deux lignes, le saut de ligne.
        #expect(local(22..<26) == "nil")
        #expect(local(10..<20) == "nil")
        // Le curseur entre deux morceaux : à la fin du premier.
        #expect(local(32..<32) == "2:8..<8")
        #expect(local(69..<69) == "6:12..<12")
    }

    @Test func theCaretIsReadFromThePieces() throws {
        let mail = try #require(mail)
        func caret(_ local: Int, in piece: Int, field: Int) -> Int? {
            mail.caret(of: mail.runs.indices.map { $0 == piece ? local..<local : 0..<0 }, fieldLocation: field)
        }
        #expect(caret(3, in: 1, field: 19) == 19)
        #expect(caret(11, in: 6, field: 66) == 68)
        // Au début d'un morceau, ou dans une ligne vide : on ne sait pas où, sauf tout au début.
        #expect(caret(0, in: 1, field: 16) == nil)
        #expect(caret(0, in: 0, field: 0) == 0)
        // Une position d'avant, plus loin que le morceau d'aujourd'hui.
        #expect(caret(30, in: 4, field: 40) == nil)
        // Une plage n'est pas un curseur, deux curseurs non plus.
        #expect(mail.caret(of: [0..<0, 3..<8, nil, nil, nil, nil, nil], fieldLocation: 19) == nil)
        #expect(mail.caret(of: [0..<0, 3..<3, 2..<2, nil, nil, nil, nil], fieldLocation: 19) == nil)
    }

    @Test func whatComesBeforeAnEmptyLineIsStillFound() throws {
        let mail = try #require(mail)
        #expect(mail.nearestStart(toFieldLocation: 0) == 0)
        #expect(mail.nearestStart(toFieldLocation: 15) == 16)
        #expect(mail.nearestStart(toFieldLocation: 16) == 16)
        #expect(mail.nearestStart(toFieldLocation: 69) == 69)
    }
}
