import Testing
@testable import SouffleCore

@Suite("Typography.fit")
struct TypographyTests {
    @Test func emptyContextKeepsTextAsIs() {
        #expect(Typography.fit("Bonjour.", after: "") == "Bonjour.")
    }

    @Test func midSentenceLowercasesAndAddsSpace() {
        #expect(Typography.fit("Demain matin.", after: "Je passe") == " demain matin.")
    }

    @Test func afterSentenceEndKeepsCapitalAndAddsSpace() {
        #expect(Typography.fit("Merci.", after: "C'est noté.") == " Merci.")
    }

    @Test func noSpaceAfterExistingSpaceOrNewline() {
        #expect(Typography.fit("Merci.", after: "Ok. ") == "Merci.")
        #expect(Typography.fit("Merci.", after: "Ok.\n") == "Merci.")
    }

    @Test func keepsAcronymsAtSentenceStart() {
        #expect(Typography.fit("API prête.", after: "et l'") == "API prête.")
    }

    @Test func aNewLineOfAListStartsASentence() {
        #expect(Typography.fit("Appeler Claire.", after: "Lundi\n☐\t") == "Appeler Claire.")
        #expect(Typography.fit("Appeler Claire.", after: "Lundi - ") == "appeler Claire.")
    }

    @Test func noSpaceBeforePunctuation() {
        #expect(Typography.fit(", puis on verra.", after: "On teste") == ", puis on verra.")
    }
}
