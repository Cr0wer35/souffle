#if LIVE_CORRECTION_PROBE
import ApplicationServices
import Carbon
import os
import SouffleCore

/// Les mesures de `WebFieldProbe`, hors du thread principal. Ce qui sort d'ici : des nombres et des oui ou non. Les
/// textes lus servent à comparer, sur place, et ne sont ni gardés ni journalisés.
enum WebFieldMeasure {
    struct Target: Sendable {
        let pid: pid_t
        let name: String
        let bundlePath: String?

        var isElectron: Bool {
            bundlePath.map { FileManager.default.fileExists(atPath: $0 + "/Contents/Frameworks/Electron Framework.framework") } ?? false
        }
    }

    private static let wakeBudget: Duration = .seconds(8)
    private static let resourceWindow: Duration = .seconds(5)
    private static let selectionBudget: Duration = .milliseconds(400)
    /// Au-delà, une mesure prendrait trop longtemps pour rien de plus.
    private static let maxPieces = 12
    private static let maxVisited = 600

    /// Les rectangles du dernier mot de chaque morceau, pour les montrer.
    static func run(_ target: Target) -> [CGRect] {
        log("begin app=\(target.name) electron=\(target.isElectron)")
        guard AXIsProcessTrusted() else { return refused("not-trusted") }
        guard !IsSecureEventInputEnabled() else { return refused("secure-input") }
        var field = readableField(target)
        log("field readable=\(field != nil) focused=\(AXNode.focused(in: target.pid)?.role ?? "none")")
        if field == nil, target.isElectron { field = wake(target) }
        guard let field else { return refused("unreadable") }
        describe(field)
        let initial = Selection(of: field)
        measureSelection(field, initial)
        let words = measurePieces(field)
        initial.restore(in: field)
        log("end app=\(target.name) words=\(words.count)")
        return words
    }

    // MARK: Le champ

    /// Les mêmes refus que la correction en direct, avant tout texte : mot de passe, recherche, champ d'une autre app.
    private static func readableField(_ target: Target) -> AXNode? {
        guard !IsSecureEventInputEnabled(), let node = AXNode.focused(in: target.pid),
              FocusedFieldRule.allowsReading(subrole: node.subrole, elementPID: node.pid, frontmostPID: target.pid),
              node.value != nil, node.selectedRange != nil else { return nil }
        return node
    }

    private static func describe(_ field: AXNode) {
        let start = ContinuousClock.now
        let value = field.value ?? ""
        let took = start.duration(to: .now).milliseconds
        let length = value.utf16.count
        let caret = field.selectedRange.map { $0.lowerBound } ?? 0
        log("""
        field role=\(field.role ?? "none") subrole=\(field.subrole ?? "none") web=\(field.attributeNames?.contains("AXDOMClassList") == true) \
        length=\(length) lines=\(value.split(separator: "\n", omittingEmptySubsequences: false).count) caret=\(caret) readMs=\(took) \
        caretRect=\(field.bounds(max(caret - 1, 0)..<max(caret, 1)) != nil) setText=\(field.canSet(kAXSelectedTextAttribute)) \
        setRange=\(field.canSet(kAXSelectedTextRangeAttribute)) setMarker=\(field.canSet(AXNode.selectedMarkers))
        """)
    }

    // MARK: Electron

    /// Demande à l'app de montrer ses champs, et compte ce que cela lui coûte.
    private static func wake(_ target: Target) -> AXNode? {
        let before = AppLoad.measure(target.bundlePath, over: resourceWindow)
        let app = AXUIElementCreateApplication(target.pid)
        let error = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let start = ContinuousClock.now
        var field: AXNode?
        while field == nil, start.duration(to: .now) < wakeBudget {
            field = readableField(target)
            if field == nil { usleep(50_000) }
        }
        log("wake error=\(error.rawValue) readable=\(field != nil) ms=\(start.duration(to: .now).milliseconds)")
        let after = AppLoad.measure(target.bundlePath, over: resourceWindow)
        let later = AppLoad.measure(target.bundlePath, over: resourceWindow)
        log("load before=\(before) after=\(after) later=\(later)")
        return field
    }

    // MARK: La sélection de la personne

    /// Le texte sélectionné avant la mesure : se lit-il, est-il le bon, peut-on le sélectionner de nouveau ?
    private static func measureSelection(_ field: AXNode, _ initial: Selection) {
        guard let range = initial.range, !range.isEmpty else { return log("selection none") }
        let start = ContinuousClock.now
        let text = field.selectedText
        let took = start.duration(to: .now).milliseconds
        let value = (field.value ?? "") as NSString
        let inValue = range.upperBound <= value.length ? value.substring(with: NSRange(range)) : nil
        let again = text.flatMap { text in reach(text, in: field) { field.select(range) } }
        log("""
        selection range=\(range.count) text=\(text?.utf16.count ?? -1) lines=\(text?.split(separator: "\n").count ?? 0) readMs=\(took) \
        sameAsValue=\(text != nil && text == inValue) selectAgainMs=\(again ?? -1)
        """)
    }

    private struct Selection {
        let range: Range<Int>?
        let markers: CFTypeRef?

        init(of field: AXNode) {
            range = field.selectedRange
            markers = field.copy(AXNode.selectedMarkers)
        }

        func restore(in field: AXNode) {
            if let markers, field.set(AXNode.selectedMarkers, markers) { return }
            if let range { field.select(range) }
        }
    }

    // MARK: Les morceaux de texte

    /// Pour chaque morceau : a-t-il une place, son dernier mot aussi, et une sélection posée dessus est-elle la bonne ?
    private static func measurePieces(_ field: AXNode) -> [CGRect] {
        let start = ContinuousClock.now
        let pieces = field.pieces(maxVisited: maxVisited) ?? []
        let took = start.duration(to: .now).milliseconds
        let joined = pieces.map(\.text).joined().filter { !$0.isWhitespace }
        let whole = (field.value ?? "").filter { !$0.isWhitespace }
        log("pieces count=\(pieces.count) walkMs=\(took) sameText=\(joined == whole) pieceLetters=\(joined.count) fieldLetters=\(whole.count)")
        return pieces.prefix(maxPieces).enumerated().compactMap { index, read in
            let (piece, value) = (read.node, read.text)
            guard !IsSecureEventInputEnabled(), let word = lastWord(of: value) else { return nil }
            let rect = piece.bounds(word)
            let wanted = (value as NSString).substring(with: NSRange(word))
            let byRange = reach(wanted, in: field) { piece.select(word) }
            let markers = field.markers(around: piece)
            let byMarkers = markers.flatMap { markers in reach(value, in: field) { field.set(AXNode.selectedMarkers, markers) } }
            log("""
            piece \(index) length=\(value.utf16.count) word=\(word.lowerBound)+\(word.count) frame=\(piece.frame != nil) \
            wordRect=\(rect.map { "\(Int($0.width))x\(Int($0.height))" } ?? "none") \
            inside=\(inside(rect, piece.frame)) setRange=\(piece.canSet(kAXSelectedTextRangeAttribute)) rangeMs=\(byRange ?? -1) \
            markers=\(markers != nil) markersMs=\(byMarkers ?? -1)
            """)
            return rect
        }
    }

    /// En combien de millisecondes le champ annonce ce texte comme sélectionné ; nil : jamais. Rien n'est sélectionné
    /// avant : la sélection d'une mesure ne doit pas faire croire que la suivante a marché.
    private static func reach(_ text: String, in field: AXNode, after select: () -> Bool) -> Int? {
        field.select(0..<0)
        let cleared = ContinuousClock.now
        while field.selectedText?.isEmpty == false {
            guard cleared.duration(to: .now) < selectionBudget else { return nil }
            usleep(5_000)
        }
        let start = ContinuousClock.now
        guard select() else { return nil }
        while start.duration(to: .now) < selectionBudget {
            if field.selectedText == text { return start.duration(to: .now).milliseconds }
            usleep(5_000)
        }
        return nil
    }

    private static func lastWord(of text: String) -> Range<Int>? {
        let text = text as NSString
        let end = text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, options: .backwards)
        guard end.location != NSNotFound else { return nil }
        let space = text.rangeOfCharacter(from: .whitespacesAndNewlines, options: .backwards, range: NSRange(location: 0, length: end.location))
        return (space.location == NSNotFound ? 0 : NSMaxRange(space))..<NSMaxRange(end)
    }

    private static func inside(_ rect: CGRect?, _ frame: CGRect?) -> Bool {
        guard let rect, let frame, !rect.isEmpty else { return false }
        return frame.insetBy(dx: -2, dy: -2).contains(rect)
    }

    private static func refused(_ reason: String) -> [CGRect] {
        log("refused reason=\(reason)")
        return []
    }

    private static func log(_ line: String) {
        Log.liveCorrection.notice("web-field \(line, privacy: .public)")
    }
}

extension Duration {
    fileprivate var milliseconds: Int { Int(self / .milliseconds(1)) }
}
#endif
