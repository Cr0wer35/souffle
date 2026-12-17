import Foundation

/// Dans une page web, les positions du champ ne sont pas celles de son texte (Chromium oublie des sauts de ligne), mais
/// chaque morceau de texte connaît les siennes. Cette carte passe des unes aux autres. Positions en UTF-16.
public struct TextRunMap: Equatable, Sendable {
    /// La place de chaque morceau dans le texte du champ, dans l'ordre.
    public let runs: [Range<Int>]
    private let length: Int

    /// nil : les morceaux, mis bout à bout, ne redonnent pas ce texte ; aucune position n'est sûre.
    public init?(value: String, runs texts: [String]) {
        let value = value as NSString
        var runs: [Range<Int>] = []
        var end = 0
        for text in texts {
            let place = value.range(of: text, options: .literal, range: NSRange(location: end, length: value.length - end))
            guard place.location != NSNotFound, Self.isGap(value, end..<place.location) else { return nil }
            runs.append(place.location..<NSMaxRange(place))
            end = NSMaxRange(place)
        }
        guard !runs.isEmpty, Self.isGap(value, end..<value.length) else { return nil }
        (self.runs, length) = (runs, value.length)
    }

    /// Entre deux morceaux : des espaces, des sauts de ligne, une image.
    private static func isGap(_ value: NSString, _ range: Range<Int>) -> Bool {
        value.substring(with: NSRange(range)).unicodeScalars.allSatisfy {
            CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "\u{FFFC}" || $0 == "\u{200B}"
        }
    }

    /// Le morceau qui contient toute cette plage, et la plage dans ce morceau. nil : elle en touche deux (un mot à moitié en
    /// gras), ou tombe entre deux. Un curseur entre deux morceaux est à la fin du premier, là où l'on vient de taper.
    public func local(_ range: Range<Int>) -> (run: Int, range: Range<Int>)? {
        guard let run = runs.firstIndex(where: { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }) else { return nil }
        let start = runs[run].lowerBound
        return (run, (range.lowerBound - start)..<(range.upperBound - start))
    }

    /// Le curseur, d'après ce que chaque morceau dit du sien. Un morceau sans curseur dit 0, comme un morceau dont le curseur
    /// est au début : si tous disent 0, on ne sait pas (nil), sauf au début du champ.
    public func caret(of locals: [Range<Int>?], fieldLocation: Int?) -> Int? {
        let found = places(of: locals)
        if found.isEmpty, locals.allSatisfy({ $0.map { $0 == 0..<0 } ?? true }) { return fieldLocation == 0 ? 0 : nil }
        guard found.count == 1, found[0].isEmpty else { return nil }
        return found[0].lowerBound
    }

    /// Ce que disent les morceaux, dans le texte du champ : juste pour un curseur ou une plage dans un seul morceau.
    public func places(of locals: [Range<Int>?]) -> [Range<Int>] {
        zip(runs, locals).compactMap { run, local in
            guard let local, local != 0..<0, local.upperBound <= run.count else { return nil }
            return (run.lowerBound + local.lowerBound)..<(run.lowerBound + local.upperBound)
        }
    }

    /// Quand `caret` ne sait pas : le début de ligne le plus probable, d'après la position que donne le champ, qui compte
    /// les lettres et une partie seulement des sauts de ligne. Assez juste pour lire ce qui précède, pas pour écrire.
    public func nearestStart(toFieldLocation location: Int) -> Int {
        var letters = 0
        var nearest = 0
        for run in runs where letters <= location {
            nearest = run.lowerBound
            letters += run.count
        }
        return location >= letters ? length : nearest
    }
}
