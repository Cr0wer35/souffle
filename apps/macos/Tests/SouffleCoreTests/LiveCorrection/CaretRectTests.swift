import Testing
import SouffleCore

@Suite("Caret rectangle probes")
struct CaretRectTests {
    @Test("A selection is measured as it is")
    func selection() {
        #expect(CaretRect.probes(selectionLocation: 4, selectionLength: 3, textLength: 20) == [4..<7])
    }

    @Test("An empty selection: the next character, then the previous one")
    func insideText() {
        #expect(CaretRect.probes(selectionLocation: 5, selectionLength: 0, textLength: 20) == [5..<6, 4..<5])
    }

    @Test("At the end of the text, only the previous character")
    func atEnd() {
        #expect(CaretRect.probes(selectionLocation: 20, selectionLength: 0, textLength: 20) == [19..<20])
        // Plage périmée au-delà du texte : ramenée à la fin.
        #expect(CaretRect.probes(selectionLocation: 30, selectionLength: 0, textLength: 20) == [19..<20])
    }

    @Test("At the start, only the next character; an empty field or no cursor gives nothing")
    func edges() {
        #expect(CaretRect.probes(selectionLocation: 0, selectionLength: 0, textLength: 20) == [0..<1])
        #expect(CaretRect.probes(selectionLocation: 0, selectionLength: 0, textLength: 0).isEmpty)
        // kCFNotFound
        #expect(CaretRect.probes(selectionLocation: -1, selectionLength: 0, textLength: 20).isEmpty)
    }
}
