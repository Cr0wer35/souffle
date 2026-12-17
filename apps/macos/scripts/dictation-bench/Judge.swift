import Foundation
import SouffleCore

private func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
}

private func words(_ text: String) -> [String] {
    plain(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

private func holds(_ text: String, word: String) -> Bool {
    let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: plain(word)) + "(?![\\p{L}\\p{N}])"
    return plain(text).range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

/// What is wrong with a text that would have been pasted; nil when nothing is.
func fault(_ pasted: String, of entry: Entry) -> String? {
    if !entry.accepted.isEmpty {
        return entry.accepted.contains { plain($0) == plain(pasted) } ? nil : "not one of the accepted texts"
    }
    for options in entry.needed where !options.contains(where: { plain(pasted).range(of: plain($0), options: .caseInsensitive) != nil }) {
        return "without « \(options.joined(separator: " | ")) »"
    }
    if let word = entry.banned.first(where: { holds(pasted, word: $0) }) { return "still holds « \(word) »" }
    if let lines = entry.lines {
        let found = pasted.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }.count
        if found != lines { return "\(found) lines, not \(lines)" }
    }
    // Over a selection or on a command, the model writes: new words are the point.
    guard !entry.isCommand, entry.field.selected.isEmpty else { return nil }
    let known = Set(words(([entry.said] + entry.dictionary + entry.snippets.map(\.expansion) + entry.needed.flatMap { $0 }).joined(separator: " ")))
    let added = words(pasted).filter { !known.contains($0) && Int($0) == nil }
    return added.count > 2 ? "added words: \(added.joined(separator: " "))" : nil
}
