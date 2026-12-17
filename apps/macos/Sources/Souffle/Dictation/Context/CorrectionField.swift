import AppKit
import ApplicationServices
import Carbon
import SouffleCore

/// Le champ lu pour la correction en direct : une fenêtre de texte autour du curseur, et où poser la suggestion.
/// Rectangles en coordonnées d'accessibilité (origine en haut à gauche de l'écran principal).
struct CorrectionField: Sendable {
    var snapshot: FieldSnapshot
    var caretRect: CGRect?
    var elementFrame: CGRect?
}

/// Le texte sélectionné dans le champ, et où poser sa carte.
struct SelectedText: Sendable {
    let bundleID: String?
    let reading: SelectionLines.Reading
    let selectionRect: CGRect?
    let elementFrame: CGRect?
}

extension FocusedTextReader {
    private static let window = 2000

    /// Lit le champ focalisé pour la correction en direct, avec les mêmes garanties que la lecture de la dictée
    /// (hors du thread principal, budget, timeout de messagerie). nil : pas de champ texte, champ mot de passe,
    /// saisie sécurisée, champ de recherche, champ d'une autre app que celle au premier plan, ou budget dépassé.
    static func readField() async -> CorrectionField? {
        await reading { field, bundleID in
            guard let snapshot = snapshot(of: field, bundleID: bundleID), let selection = field.selection else { return nil }
            let caret = CaretRect.probes(selectionLocation: selection.lowerBound, selectionLength: selection.count,
                                         textLength: field.text.utf16.count).lazy.compactMap(field.bounds).first
            return CorrectionField(snapshot: snapshot, caretRect: caret, elementFrame: field.node.frame)
        }
    }

    /// Le texte sélectionné, avec les mêmes contrôles que `readField`. nil : rien de sélectionné, ou rien à lire ici.
    static func readSelection() async -> SelectedText? {
        await reading { field, bundleID in
            let range = field.selection
            let selected = range.map { (field.text as NSString).substring(with: NSRange($0)) } ?? field.selectedText ?? ""
            guard !selected.isEmpty else { return nil }
            let rect = range.flatMap { range in
                field.bounds(range) ?? CaretRect.probes(selectionLocation: range.lowerBound, selectionLength: range.count,
                                                        textLength: field.text.utf16.count).lazy.compactMap(field.bounds).first
            }
            return SelectedText(bundleID: bundleID,
                                reading: SelectionLines.read(selected, start: range?.lowerBound, in: field.text),
                                selectionRect: rect, elementFrame: field.node.frame)
        }
    }

    /// Relit le champ focalisé pour y appliquer une correction, avec les mêmes contrôles que `readField` :
    /// sa fenêtre de texte, sa longueur, et de quoi y poser la sélection.
    static func readEditableField() async -> EditableField? {
        await reading { field, bundleID in
            snapshot(of: field, bundleID: bundleID).map { EditableField(snapshot: $0, read: field) }
        }
    }

    /// Où souligner chaque plage (UTF-16, absolue dans le champ), en coordonnées d'accessibilité, avec les mêmes
    /// contrôles que `readField`, dans la même lecture que la vérification du paragraphe. nil pour le tout si le champ
    /// focalisé n'est plus celui lu (`fieldID`), si `expected` n'y est plus tel quel (les plages ne désignent plus
    /// les mêmes mots) ou si le budget est dépassé ; nil pour une plage que l'accessibilité ne sait pas placer sur
    /// une ligne.
    static func underlineRects(for ranges: [Range<Int>], in expected: TextBlock, fieldID: Int) async -> [CGRect?]? {
        await reading { field, bundleID in
            // Le texte peut être relu autour de la ligne elle-même : le curseur a pu partir là où sa place est inconnue.
            let around = FieldSnapshot(bundleID: bundleID, fieldID: field.node.id, value: field.text,
                                       cursorUTF16: expected.utf16Range.upperBound, window: window)
            guard field.node.id == fieldID, expected.isUnchanged(in: around) else { return nil }
            let length = field.text.utf16.count
            return ranges.map { range in
                guard !range.isEmpty, range.upperBound <= length else { return nil }
                return CorrectionSpan.underlineRect(span: field.bounds(range),
                                                    firstCharacter: field.bounds(range.lowerBound..<(range.lowerBound + 1)))
            }
        }
    }

    /// Un champ que la correction en direct a le droit de lire, lu hors du thread principal, dans un budget.
    @MainActor
    private static func reading<T: Sendable>(budget: Duration = .milliseconds(300),
                                             _ use: @escaping @Sendable (FieldReading, String?) -> T?) async -> T? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier
        return await race(budget: budget, fallback: nil) { () -> T? in
            // Saisie sécurisée d'abord ; puis le type du champ et son app, avant d'en lire le texte.
            guard !IsSecureEventInputEnabled(), let node = AXNode.focused(orIn: pid),
                  FocusedFieldRule.allowsReading(subrole: node.subrole, elementPID: node.pid, frontmostPID: pid),
                  let field = FieldReading(node) else { return nil }
            return use(field, bundleID)
        }
    }

    private static func snapshot(of field: FieldReading, bundleID: String?) -> FieldSnapshot? {
        field.selection.map {
            FieldSnapshot(bundleID: bundleID, fieldID: field.node.id, value: field.text, cursorUTF16: $0.lowerBound, window: window)
        }
    }
}

/// Le champ focalisé, relu au moment d'appliquer une correction. Chaque appel AX est borné par le timeout de
/// messagerie : à faire hors du thread principal.
struct EditableField: Sendable {
    let snapshot: FieldSnapshot
    /// Le champ au moment de sa lecture.
    let read: FieldReading

    /// Longueur UTF-16 du champ entier.
    var length: Int { read.text.utf16.count }

    /// Le champ maintenant. nil : l'app ne répond pas, ou la page se refait et ses morceaux ne redonnent pas encore son texte.
    func readAgain() -> FieldReading? {
        FieldReading(read.node).flatMap { read.readsPieces && !$0.isTrusted ? nil : $0 }
    }

    /// Avant de coller et avant chaque écriture de sélection : le focus a-t-il quitté ce champ, ou est-il passé dans un
    /// champ mot de passe ou sous saisie sécurisée ? (`ApplyCancelRule.cancelsWrite`). Un focus inconnu (l'app ne
    /// répond pas) compte comme parti : rien n'est écrit sans le savoir.
    func focusMovedAway() -> Bool {
        focus() != .onReadField
    }

    /// Où est le focus : sur ce champ, ailleurs, ou inconnu si l'app ne répond pas (`ApplyCancelRule.focus`).
    func focus() -> ApplyCancelRule.Focus {
        let focused = AXNode.focused(orIn: read.node.pid)
        return ApplyCancelRule.focus(focusedIsReadField: focused.map(read.node.isSame), subrole: focused?.subrole,
                                     secureInput: IsSecureEventInputEnabled())
    }
}
