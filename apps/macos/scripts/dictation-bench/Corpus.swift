import Foundation
import SouffleCore

/// One made-up dictation, and what is expected of it (`corpus/README.md`).
struct Entry {
    var style = AppStyle.neutral
    var tone: Tone?
    var kind = ""
    var field = DictationPrompt.Field(appName: nil, bundleID: nil)
    var dictionary: [String] = []
    var snippets: [Snippet] = []
    var said = ""
    var isCommand = false
    var accepted: [String] = []
    var needed: [[String]] = []
    var banned: [String] = []
    var lines: Int?
}

/// An app of each style, as the Mac names it.
private let apps: [AppStyle: (String, String)] = [
    .technical: ("Terminal", "com.apple.Terminal"), .message: ("Slack", "com.tinyspeck.slackmacgap"), .mail: ("Mail", "com.apple.mail"),
    .document: ("Notes", "com.apple.Notes"), .neutral: ("Safari", "com.apple.Safari"),
]

func load(_ path: String) throws -> [Entry] {
    var entries: [Entry] = []
    for raw in try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n") where !raw.isEmpty {
        if raw.hasPrefix("@ ") {
            let parts = raw.dropFirst(2).split(separator: " ").map(String.init)
            var entry = Entry(style: AppStyle(rawValue: parts[0])!, kind: parts[2])
            entry.tone = entry.style.toneFamily.map { Tone(rawValue: parts[1]) ?? $0.defaultTone }
            (entry.field.appName, entry.field.bundleID) = apps[entry.style]!
            entries.append(entry)
        } else {
            read(raw.replacingOccurrences(of: "\\n", with: "\n"), into: &entries[entries.count - 1])
        }
    }
    return entries
}

private func read(_ line: String, into entry: inout Entry) {
    func value(_ name: String) -> String? { line.hasPrefix(name + " ") ? String(line.dropFirst(name.count + 1)) : nil }
    if let text = value("said:") { entry.said = text }
    else if let text = value("asked:") { (entry.said, entry.isCommand) = (text, true) }
    else if let text = value("before:") { entry.field.before = text }
    else if let text = value("selected:") { entry.field.selected = text }
    else if let text = value("after:") { entry.field.after = text }
    else if let text = value("dictionary:") { entry.dictionary = text.components(separatedBy: ", ") }
    else if let text = value("shortcut:") {
        let parts = text.components(separatedBy: " => ")
        entry.snippets.append(Snippet(trigger: parts[0], expansion: parts[1]))
    }
    else if let text = value("=") { entry.accepted.append(text) }
    else if let text = value("+") { entry.needed.append(text.components(separatedBy: " | ")) }
    else if let text = value("-") { entry.banned.append(text) }
    else if let text = value("lines:") { entry.lines = Int(text)! }
    else { fatalError("unreadable line of the corpus: \(line)") }
}
