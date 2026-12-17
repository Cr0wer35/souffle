import Foundation
import Testing
@testable import SouffleCore

@Suite("FieldSnapshot read window")
struct FieldSnapshotWindowTests {
    private func read(_ value: String, cursor: Int, window: Int) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.apple.notes", fieldID: 7, value: value, cursorUTF16: cursor, window: window)
    }

    @Test("A short field is read whole, nothing clipped")
    func wholeField() {
        let snapshot = read("Bonjour à tous", cursor: 7, window: 2_000)
        #expect(snapshot.text == "Bonjour à tous")
        #expect(snapshot.textStartUTF16 == 0)
        #expect(!snapshot.isClippedBefore && !snapshot.isClippedAfter)
        #expect(snapshot.cursorUTF16 == 7)
    }

    @Test("A long field is cut around the cursor, offsets stay absolute")
    func windowAroundCursor() {
        let value = String(repeating: "a", count: 100) + "CURSOR" + String(repeating: "b", count: 100)
        let snapshot = read(value, cursor: 103, window: 10)
        #expect(snapshot.textStartUTF16 == 93)
        #expect(snapshot.text == String(repeating: "a", count: 7) + "CURSOR" + String(repeating: "b", count: 7))
        #expect(snapshot.isClippedBefore && snapshot.isClippedAfter)
        #expect(snapshot.cursorUTF16 == 103)
        #expect(snapshot.cursorInWindow == 10)
    }

    @Test("Only the side that continues is clipped")
    func oneSideClipped() {
        let value = "début " + String(repeating: "x", count: 50)
        let atStart = read(value, cursor: 2, window: 10)
        #expect(!atStart.isClippedBefore && atStart.isClippedAfter)
        let atEnd = read(value, cursor: 56, window: 10)
        #expect(atEnd.isClippedBefore && !atEnd.isClippedAfter)
    }

    @Test("A window edge never splits a character made of two UTF-16 units")
    func surrogatePairs() {
        let value = "ab😀cd😀ef"
        // Fenêtre de 1 autour de 3 : le bord gauche tomberait au milieu du premier emoji (unités 2-3).
        let snapshot = read(value, cursor: 4, window: 1)
        #expect(snapshot.text == "😀c")
        #expect(snapshot.textStartUTF16 == 2)
        #expect((snapshot.text as NSString).length == 3)
        let right = read(value, cursor: 6, window: 1)
        #expect(right.text == "d😀")
        #expect(right.textStartUTF16 == 5)
    }

    @Test("A window edge never splits a composed accent or a multi-unit emoji")
    func composedCharacters() {
        // « é » écrit e + accent combinant (2 unités), puis un drapeau (4 unités) et une famille ZWJ (8 unités).
        let value = "ze\u{0301}z🇫🇷z👩‍👩‍👧z"
        // Bord gauche entre « e » et son accent : la fenêtre recule jusqu'à « e ».
        let accent = read(value, cursor: 3, window: 1)
        #expect(accent.text == "e\u{0301}z")
        #expect(accent.textStartUTF16 == 1)
        // Bords au milieu du drapeau (unités 4-7) : le drapeau entier.
        let flag = read(value, cursor: 6, window: 1)
        #expect(flag.text == "🇫🇷")
        #expect(flag.textStartUTF16 == 4)
        // Au milieu de la famille (unités 9-16) : la famille entière.
        let family = read(value, cursor: 12, window: 2)
        #expect(family.text == "👩‍👩‍👧")
        #expect(family.textStartUTF16 == 9)
        #expect((family.text as NSString).length == 8)
    }

    @Test("A cursor outside the field (missing or stale range) is clamped")
    func clampedCursor() {
        #expect(read("Bonjour", cursor: -1, window: 10).cursorUTF16 == 0)
        #expect(read("Bonjour", cursor: 99, window: 10).cursorUTF16 == 7)
        #expect(read("", cursor: 0, window: 10).text == "")
    }
}
