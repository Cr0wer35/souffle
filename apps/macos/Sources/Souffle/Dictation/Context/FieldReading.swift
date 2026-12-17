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
    /// Dans une page web, le texte sélectionné, seul à être juste d'un paragraphe à l'autre. nil : pas de réponse.
    private let webSelectedText: String?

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
        guard let text = node.value, let selection = node.selectedRange, let names = node.attributeNames else { return nil }
        (self.node, self.text, fieldSelection) = (node, text, selection)
        isWeb = names.contains("AXDOMClassList")
        webSelectedText = isWeb ? node.selectedText : nil
        // Safari a lui aussi des morceaux, mais on n'y sélectionne pas : ses positions de champ sont bonnes.
        aim = isWeb && names.contains("ChromeAXNodeId") ? Self.aim(in: node, text: text) : .field
    }

    private static func aim(in node: AXNode, text: String) -> Aim {
        guard let pieces = node.pieces(maxVisited: maxVisited) else { return .untrusted }
        // Un champ de formulaire n'a pas de morceaux : ses positions sont bonnes.
        if pieces.isEmpty { return .field }
        return TextRunMap(value: text, runs: pieces.map(\.text)).map { .pieces(pieces, $0) } ?? .untrusted
    }

    var isTrusted: Bool {
        if case .untrusted = aim { false } else { true }
    }

    var readsPieces: Bool {
        if case .pieces = aim { true } else { false }
    }

    /// nil : dans une page, on ne sait pas où (curseur au début d'un morceau ou dans une ligne vide, mots présents deux fois).
    var selection: Range<Int>? {
        guard isWeb else { return fieldSelection }
        guard let webSelectedText else { return nil }
        guard webSelectedText.isEmpty else {
            return WebSelection.place(of: webSelectedText, in: text, fieldLocation: fieldSelection?.lowerBound, reported: reported)
        }
        guard case .pieces(let pieces, let map) = aim else { return fieldSelection }
        return map.caret(of: pieces.map(\.selection), fieldLocation: fieldSelection?.lowerBound).map { $0..<$0 }
    }

    /// Les places que donnent les morceaux, ou le champ quand il compte comme son texte.
    private var reported: [Range<Int>] {
        switch aim {
        case .pieces(let pieces, let map): map.places(of: pieces.map(\.selection))
        case .field: fieldSelection.map { [$0] } ?? []
        case .untrusted: []
        }
    }

    /// Comme `selection`, ou le début de ligne le plus probable d'un curseur : pour lire autour de lui, jamais pour écrire.
    /// Des mots sélectionnés dont la place est inconnue restent nil : ils ne doivent pas passer pour « rien de sélectionné ».
    var likelySelection: Range<Int>? {
        if let selection { return selection }
        guard webSelectedText?.isEmpty == true, case .pieces(_, let map) = aim, let location = fieldSelection?.lowerBound else { return nil }
        let start = map.nearestStart(toFieldLocation: location)
        return start..<start
    }

    var selectedText: String? { isWeb ? webSelectedText : node.selectedText }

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
