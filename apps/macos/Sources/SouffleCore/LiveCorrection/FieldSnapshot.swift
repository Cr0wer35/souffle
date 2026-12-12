import Foundation

/// Ce que la lecture d'accessibilité rend du champ où l'on tape : une fenêtre de texte autour du curseur.
/// Tous les décalages sont en UTF-16 (l'unité de l'API d'accessibilité) et absolus dans le champ.
public struct FieldSnapshot: Equatable, Sendable {
    public var bundleID: String?
    /// Identité du champ fournie par l'appelant (hash de l'élément d'accessibilité) : distingue deux champs d'une même app.
    public var fieldID: Int?
    /// La fenêtre lue, qui commence à `textStartUTF16` dans le champ.
    public var text: String
    public var textStartUTF16: Int
    /// Le champ continue avant (ou après) la fenêtre : un paragraphe qui touche ce bord est peut-être coupé.
    public var isClippedBefore: Bool
    public var isClippedAfter: Bool
    public var cursorUTF16: Int

    public init(bundleID: String?, fieldID: Int?, text: String, textStartUTF16: Int = 0,
                isClippedBefore: Bool = false, isClippedAfter: Bool = false, cursorUTF16: Int) {
        self.bundleID = bundleID
        self.fieldID = fieldID
        self.text = text
        self.textStartUTF16 = textStartUTF16
        self.isClippedBefore = isClippedBefore
        self.isClippedAfter = isClippedAfter
        self.cursorUTF16 = cursorUTF16
    }

    /// Position du curseur dans `text`, ou nil s'il est hors de la fenêtre.
    var cursorInWindow: Int? {
        let local = cursorUTF16 - textStartUTF16
        return (0...(text as NSString).length).contains(local) ? local : nil
    }

    /// Curseur au tout début d'un champ non vide : c'est ce que rendent les apps Electron qui ne savent pas
    /// où est le curseur. On ne s'y fie pas.
    var hasUnreliableCursor: Bool {
        cursorUTF16 == 0 && !text.isEmpty
    }

    /// La dernière chose tapée avant le curseur (espaces ignorés) termine une phrase.
    var endsSentenceBeforeCursor: Bool {
        guard let local = cursorInWindow else { return false }
        let before = (text as NSString).substring(to: local)
        guard let last = before.last(where: { !$0.isWhitespace }) else { return false }
        return ".!?…".contains(last)
    }
}
