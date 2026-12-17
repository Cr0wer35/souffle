import AppKit
import SouffleCore

// Reads, corrects and puts the caret back in each case of `page.html`, as `CorrectionInserter` does, without a keyboard.
// The texts are made up: they can be printed.
let pid = pid_t(CommandLine.arguments[1])!
let window = AXNode.application(pid)
var (last, failures, done) = ("", 0, 0)

func title() -> String {
    guard let windows = window.copy("AXWindows") as? [AXUIElement], let first = windows.first else { return "" }
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(first, "AXTitle" as CFString, &value) == .success ? value as? String ?? "" : ""
}

func wait(_ what: () -> Bool) -> Bool {
    for _ in 0..<80 { if what() { return true }; usleep(10_000) }
    return false
}

/// nil : tout est juste ; sinon ce qui ne va pas.
func check() -> String? {
    let start = Date()
    guard let node = AXNode.focused(in: pid), let field = FieldReading(node) else { return "unreadable" }
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    let text = field.text as NSString
    let caret = NSMaxRange(text.range(of: "ici"))
    guard field.selection == caret..<caret else { return "caret \(String(describing: field.selection)), not \(caret), in \(field.text.debugDescription)" }
    let snapshot = FieldSnapshot(bundleID: nil, fieldID: 1, value: field.text, cursorUTF16: caret, window: 2_000)
    guard let line = TextBlock.around(snapshot) else { return "no line" }
    let word = (line.text as NSString).range(of: "renvoi")
    let place = (line.utf16Range.lowerBound + word.location)..<(line.utf16Range.lowerBound + NSMaxRange(word))
    guard ApplyCancelRule.canAim(in: line, positions: field.positions(in: line)) else { return "not aimed at" }
    guard let rect = field.bounds(place), rect.width > 20 else { return "word not placed" }
    guard field.select(place) else { return "selection refused" }
    guard wait({ FieldReading(node).map { ApplyCancelRule.selectionIsPlaced(wanted: place, original: "renvoi", selection: $0.selection,
                                                                          selectedText: $0.selectedText, isWeb: $0.isWeb) } ?? false })
    else { return "selection not seen" }
    let wanted = text.replacingCharacters(in: NSRange(place), with: "renvoie")
    let edit = TextEdit(utf16Range: place, replacement: "renvoie")
    var step = ApplyCancelRule.RestoreStep.wait
    _ = wait {
        guard let now = FieldReading(node), now.isTrusted else { return false }
        step = ApplyCancelRule.restoreStep(edit, original: "renvoi", cursorAfter: caret + 1, value: now.text, selection: now.selection,
                                           fieldLengthBefore: text.length, focus: .onReadField)
        if case .put(let caret) = step { now.select(caret..<caret) }
        return step != .wait
    }
    guard step == .put(caret + 1) else { return "caret step \(step)" }
    guard wait({ FieldReading(node)?.selection == (caret + 1)..<(caret + 1) }) else { return "caret not put back" }
    guard FieldReading(node)?.text == wanted else { return "text \(FieldReading(node)?.text.debugDescription ?? "nil")" }
    print("    read in \(ms) ms, word \(Int(rect.width))x\(Int(rect.height))")
    return nil
}

/// nil : the selection is read whole, from « début » to « ici ».
func checkSelection() -> String? {
    guard let node = AXNode.focused(in: pid), let field = FieldReading(node) else { return "unreadable" }
    let text = field.text as NSString
    let start = text.range(of: "début").location, end = NSMaxRange(text.range(of: "ici"))
    guard let selection = field.selection else { return "no selection" }
    let after = text.substring(with: NSRange(location: end, length: max(0, selection.upperBound - end)))
    guard selection.lowerBound == start, selection.upperBound >= end, after.allSatisfy(\.isNewline) else {
        return "\(selection), not \(start..<end), in \(field.text.debugDescription)"
    }
    return nil
}

while true {
    usleep(50_000)
    let title = title()
    if title.hasPrefix("end") { break }
    guard title.hasPrefix("case"), title != last else { continue }
    last = title
    usleep(300_000)
    let problem = title.hasPrefix("case select") ? checkSelection() : check()
    done += 1
    if problem != nil { failures += 1 }
    print(problem == nil ? "ok " : "NO ", title.components(separatedBy: " - ")[0], problem ?? "")
}
print("\(done - failures) of \(done)")
exit(failures == 0 && done > 0 ? 0 : 1)
