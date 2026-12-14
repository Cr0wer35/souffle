import ApplicationServices
import SouffleCore

/// Un champ lu d'un coup : son texte, la sélection, et comment y désigner des mots. Les positions sont toujours celles du
/// texte, en UTF-16, même dans une page web où celles du champ sont fausses (`TextRunMap`).
struct FieldReading: Sendable {
    let node: AXNode
    let text: String
    let isWeb: Bool
    private let aim: Aim
    /// La sélection telle que le champ la donne.
    private let fieldSelection: Range<Int>?

    private enum Aim: Sendable {
        case field
        /// Chromium : par les morceaux de texte, seuls à connaître leurs positions.
        case pieces([AXNode.Piece], TextRunMap)
        /// Une page web dont les morceaux ne redonnent pas le texte.
        case untrusted
    }

    /// Une page plus grande que cela n'est pas un message : on s'en tient à sa première ligne.
    private static let maxVisited = 400

    /// nil : pas un champ de texte, ou l'app ne répond pas.
    init?(_ node: AXNode) {
        guard let text = node.value, let selection = node.selectedRange, let isWeb = node.isInWebPage else { return nil }
        (self.node, self.text, self.isWeb, fieldSelection) = (node, text, isWeb, selection)
        aim = isWeb ? Self.aim(in: node, text: text) : .field
    }

    private static func aim(in node: AXNode, text: String) -> Aim {
        guard let pieces = node.pieces(maxVisited: maxVisited) else { return .untrusted }
        // Un champ de formulaire n'a pas de morceaux ; Safari en a, mais on n'y sélectionne pas : ses positions de champ sont bonnes.
        guard let first = pieces.first, first.node.canSet(kAXSelectedTextRangeAttribute) else { return .field }
        return TextRunMap(value: text, runs: pieces.map(\.text)).map { .pieces(pieces, $0) } ?? .untrusted
    }

    var isTrusted: Bool {
        if case .untrusted = aim { false } else { true }
    }

    var readsPieces: Bool {
        if case .pieces = aim { true } else { false }
    }

    /// nil : dans une page, au début d'un morceau ou dans une ligne vide, on ne sait pas laquelle.
    var selection: Range<Int>? {
        guard case .pieces(let pieces, let map) = aim else { return fieldSelection }
        return map.selection(of: pieces.map(\.selection), fieldLocation: fieldSelection?.lowerBound)
    }

    /// Comme `selection`, ou le début de ligne le plus probable : pour lire autour du curseur, jamais pour écrire.
    var likelySelection: Range<Int>? {
        if let selection { return selection }
        guard case .pieces(_, let map) = aim, let location = fieldSelection?.lowerBound else { return nil }
        let start = map.nearestStart(toFieldLocation: location)
        return start..<start
    }

    var selectedText: String? { node.selectedText }

    /// Ce que valent les positions pour écrire dans cette ligne. Une page sans morceaux le prouve en redonnant la ligne.
    func positions(in line: TextBlock) -> ApplyCancelRule.Positions {
        switch aim {
        case .pieces: .exact
        case .untrusted: .firstLineOnly
        case .field: !isWeb || node.string(line.utf16Range) == line.text ? .exact : .firstLineOnly
        }
    }

    /// Demande cette sélection. L'app peut la poser en retard, ou ailleurs : à relire. Faux : refusée, ou à cheval sur deux
    /// morceaux.
    @discardableResult
    func select(_ range: Range<Int>) -> Bool {
        guard case .pieces(let pieces, let map) = aim else { return node.select(range) }
        return map.local(range).map { pieces[$0.run].node.select($0.range) } ?? false
    }

    func bounds(_ range: Range<Int>) -> CGRect? {
        guard case .pieces(let pieces, let map) = aim else { return node.bounds(range) }
        return map.local(range).flatMap { pieces[$0.run].node.bounds($0.range) }
    }
}
