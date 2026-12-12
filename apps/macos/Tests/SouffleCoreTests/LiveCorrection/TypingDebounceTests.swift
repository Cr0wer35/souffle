import Testing
@testable import SouffleCore

@Suite("TypingDebounce")
struct TypingDebounceTests {
    private func read(_ text: String, field: Int = 1) -> (TextBlock, FieldSnapshot) {
        let snapshot = FieldSnapshot(bundleID: "com.apple.notes", fieldID: field, text: text, cursorUTF16: text.utf16.count)
        return (TextBlock.around(snapshot)!, snapshot)
    }

    @Test("A paragraph never read counts from zero")
    func firstRead() {
        var debounce = TypingDebounce(minNewWords: 3)
        let (block, field) = read("un deux trois quatre")
        let asks1 = debounce.shouldRequest(block, in: field)
        #expect(asks1)
    }

    @Test("New words are counted against the last request, per field")
    func perField() {
        var debounce = TypingDebounce(minNewWords: 3)
        let (block, field) = read("un deux trois quatre")
        _ = debounce.shouldRequest(block, in: field)
        let (two, twoField) = read("un deux trois quatre cinq six")
        let asks2 = debounce.shouldRequest(two, in: twoField)
        #expect(!asks2)
        let (three, threeField) = read("un deux trois quatre cinq six sept")
        let asks3 = debounce.shouldRequest(three, in: threeField)
        #expect(asks3)
        let (other, otherField) = read("un deux trois quatre", field: 2)
        let asks4 = debounce.shouldRequest(other, in: otherField)
        #expect(asks4)
    }

    @Test("Deleted words reset the count without a request")
    func deletion() {
        var debounce = TypingDebounce(minNewWords: 3)
        let (long, longField) = read("un deux trois quatre cinq six")
        _ = debounce.shouldRequest(long, in: longField)
        let (short, shortField) = read("un deux trois quatre")
        let asks5 = debounce.shouldRequest(short, in: shortField)
        #expect(!asks5)
    }

    @Test("A baseline read never asks")
    func baseline() {
        var debounce = TypingDebounce(minNewWords: 3)
        debounce.takeNextReadAsBaseline()
        let (block, field) = read("un texte dicté de plusieurs mots.")
        let asks6 = debounce.shouldRequest(block, in: field)
        #expect(!asks6)
    }
}
