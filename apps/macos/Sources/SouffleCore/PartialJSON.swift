/// Un objet JSON dont la fin n'est pas encore arrivée, refermé là où il en est pour se lire tout de suite.
public enum PartialJSON {
    /// Les deux façons de refermer ce qui est arrivé, la plus complète d'abord : telle quelle, puis sans l'élément à
    /// peine commencé (une clé, un mot-clé, une virgule). La première qui se lit est la bonne.
    static func closings(of text: String) -> [String] {
        var open: [Character] = []
        var inString = false
        /// Ce qui commence par une barre oblique et n'est pas fini : `\`, puis jusqu'à quatre chiffres après `\u`.
        var escape: String?
        var safe: (end: String.Index, open: [Character]) = (text.startIndex, [])
        for index in text.indices {
            let character = text[index]
            if let started = escape {
                let sofar = started + String(character)
                escape = sofar == "\\u" || (sofar.hasPrefix("\\u") && sofar.count < 6) ? sofar : nil
            } else if inString {
                if character == "\\" { escape = "\\" } else if character == "\"" { inString = false }
            } else {
                switch character {
                case "\"": inString = true
                case "{", "[":
                    open.append(character == "{" ? "}" : "]")
                    safe = (text.index(after: index), open)
                case "}", "]": _ = open.popLast()
                case ",": safe = (index, open)
                default: break
                }
            }
        }
        let whole = text.dropLast(escape?.count ?? 0) + (inString ? "\"" : "")
        return [whole + String(open.reversed()), text[..<safe.end] + String(safe.open.reversed())]
    }
}
