/// Ce que la ligne proposée a le droit de contenir : chaque mot, signe ou emoji y est autant de fois que dans la ligne
/// tapée ou dans la réponse. Jamais moins que dans les deux (perdu), jamais plus (doublé).
struct WordCount {
    private let typed: [String: Int]
    private let corrected: [String: Int]

    init(typed: String, corrected: String) {
        (self.typed, self.corrected) = (Self.count(typed), Self.count(corrected))
    }

    func allow(_ line: String) -> Bool {
        let found = Self.count(line)
        return Set(typed.keys).union(corrected.keys).union(found.keys).allSatisfy { word in
            let (old, new) = (typed[word] ?? 0, corrected[word] ?? 0)
            return (min(old, new)...max(old, new)).contains(found[word] ?? 0)
        }
    }

    /// `old` est toujours dans la réponse, ailleurs : `new` ne le corrige pas, c'est un mot de plus.
    func adds(_ new: String, inPlaceOf old: String) -> Bool {
        let moved = Self.count(old).keys
        return !moved.isEmpty && moved.allSatisfy { corrected[$0, default: 0] >= typed[$0, default: 0] } && !wereTyped(new)
    }

    func wereTyped(_ text: String) -> Bool { Self.count(text).keys.allSatisfy { typed[$0] != nil } }

    /// Sans la casse : `CorrectionRestraint` rend une minuscule.
    private static func count(_ text: String) -> [String: Int] {
        Token.split(text.lowercased()).filter { !$0.isSpace }.reduce(into: [:]) { $0[String($1.text), default: 0] += 1 }
    }
}
