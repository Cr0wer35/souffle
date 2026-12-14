import Foundation

/// Pendant qu'une correction s'applique, faut-il l'annuler ? Toute touche qui atteint l'app l'annule, Tab compris, et
/// rien n'est collé ailleurs que dans le champ lu (relecture du 2026-12-12).
public enum ApplyCancelRule {
    /// Un Tab simple vu par l'observateur passif a-t-il atteint l'app ? Non seulement si le tap pouvait l'avaler
    /// (`swallowable` : un tap existe et ce n'est pas une répétition) et qu'il était armé à cet instant. Instants en
    /// secondes depuis le démarrage, l'horloge de `NSEvent.timestamp`.
    public static func plainTabReachedApp(at time: Double, swallowable: Bool, armedUntil: Double) -> Bool {
        !swallowable || time >= armedUntil
    }

    /// Avant Cmd+V et avant chaque écriture de sélection après la lecture : ne rien écrire si le champ qui a le focus
    /// n'est plus celui qui a été lu, s'il est un champ mot de passe ou de recherche, ou si la saisie sécurisée est
    /// active. Une sélection écrite dans le champ quitté pourrait y ramener le focus, et le mot de passe tapé ensuite.
    public static func cancelsWrite(focusIsReadField: Bool, subrole: String?, secureInput: Bool) -> Bool {
        !focusIsReadField || secureInput || subrole.map(FocusedFieldRule.excludedSubroles.contains) ?? false
    }

    /// Où est le focus, d'après une requête d'accessibilité.
    public enum Focus: Equatable, Sendable {
        case onReadField
        /// Un autre élément, un champ mot de passe ou de recherche, ou la saisie sécurisée active.
        case elsewhere
        /// L'app n'a pas répondu à temps (occupée par le collage) : ne rien écrire, mais rien ne dit que le focus est
        /// parti.
        case unknown
    }

    /// `focusedIsReadField` nil : la requête du focus est restée sans réponse. La saisie sécurisée, elle, se sait
    /// toujours : elle l'emporte.
    public static func focus(focusedIsReadField: Bool?, subrole: String?, secureInput: Bool) -> Focus {
        if secureInput { return .elsewhere }
        guard let focusedIsReadField else { return .unknown }
        return cancelsWrite(focusIsReadField: focusedIsReadField, subrole: subrole, secureInput: false) ? .elsewhere : .onReadField
    }

    /// Le Tab avalé n'est rendu que si Cmd+V n'est pas parti : après le collage, il s'insérerait derrière la
    /// correction. Ni si les mots sont peut-être encore sélectionnés : il les remplacerait. Refusée, la correction est à coller soi-même : un Tab
    /// rendu sortirait du champ.
    public static func replaysSwallowedTab(after outcome: LiveCorrectionMachine.ApplyOutcome) -> Bool {
        switch outcome {
        case .stale, .cancelled: true
        case .applied, .cancelledWithoutTab, .refused: false
        }
    }

    /// Après Cmd+V, à chaque relevé du champ : que faire du curseur.
    public enum RestoreStep: Equatable, Sendable {
        /// Le collage n'est pas encore dans le champ (le texte tapé y est encore), ou l'app ne répond pas (valeur,
        /// sélection ou focus).
        case wait
        /// Le remettre ici.
        case put(Int)
        /// Ne rien écrire.
        case leave(Leave)

        public enum Leave: String, Sendable {
            case focusMoved = "focus moved"
            /// Le curseur n'est plus juste derrière le collage (un clic) : il reste où l'utilisateur l'a mis.
            case caretMoved = "caret moved"
            /// Ni le texte d'avant ni le collage suivi de ce qui a été tapé : effacé ou modifié (Retour arrière).
            case edited = "edited after paste"
        }
    }

    /// `original` : le texte tapé de la plage, avant le collage. `cursorAfter` : où remettre le curseur, calculé avant.
    /// Le collage se reconnaît au remplacement à sa place, suivi de ce qui a été tapé juste après (`typed` unités, le
    /// curseur juste derrière) ; le texte seul ne suffit pas (« de de » → « de » : « de » y est déjà avant).
    public static func restoreStep(_ edit: TextEdit, original: String, cursorAfter: Int, value: String,
                                   selection: Range<Int>?, fieldLengthBefore: Int, focus: Focus) -> RestoreStep {
        switch focus {
        case .elsewhere: return .leave(.focusMoved)
        case .unknown: return .wait
        case .onReadField: break
        }
        let units = value.utf16
        let start = edit.utf16Range.lowerBound
        func holds(_ text: String) -> Bool { units.dropFirst(start).prefix(text.utf16.count).elementsEqual(text.utf16) }
        if units.count == fieldLengthBefore, holds(original) { return .wait }
        let typed = units.count - (fieldLengthBefore - edit.utf16Range.count + edit.replacement.utf16.count)
        guard typed >= 0, holds(edit.replacement) else { return .leave(.edited) }
        guard let selection else { return .wait }
        let end = start + edit.replacement.utf16.count
        guard selection == (end + typed)..<(end + typed) else { return .leave(.caretMoved) }
        return .put(cursorAfter >= end ? cursorAfter + typed : cursorAfter)
    }

    /// ⌘Z juste après une acceptation, à chaque relevé du champ. Notes rend le texte d'origine et le laisse sélectionné
    /// (essai en direct du 2026-12-12) : la touche suivante le remplacerait. Le curseur revient où il était avant
    /// l'acceptation (`cursorBefore`) seulement si le paragraphe d'origine (`expected`) est revenu tel quel et que la
    /// sélection est exactement la plage remplacée ; tant que la correction est là, l'annulation n'est pas encore
    /// passée. Tout le reste : ne rien écrire.
    public static func undoStep(_ edit: TextEdit, expected: TextBlock, cursorBefore: Int, value: String,
                                selection: Range<Int>?, focus: Focus) -> RestoreStep {
        switch focus {
        case .elsewhere: return .leave(.focusMoved)
        case .unknown: return .wait
        case .onReadField: break
        }
        let units = value.utf16
        func holds(_ text: String, at start: Int) -> Bool {
            units.count >= start + text.utf16.count && units.dropFirst(start).prefix(text.utf16.count).elementsEqual(text.utf16)
        }
        let restored = holds(expected.text, at: expected.utf16Range.lowerBound)
        if restored, let selection {
            return selection == edit.utf16Range ? .put(cursorBefore) : .leave(.caretMoved)
        }
        if restored || holds(edit.replacement, at: edit.utf16Range.lowerBound) { return .wait }
        return .leave(.edited)
    }

    /// Ce que valent les positions d'un champ.
    public enum Positions: Equatable, Sendable {
        /// Celles de son texte : une app native, ou une page web qui l'a prouvé.
        case exact
        /// Une page web peut compter ses positions sans tous les sauts de ligne de son texte : après une première ligne,
        /// elles peuvent désigner d'autres mots, que la touche suivante effacerait.
        case firstLineOnly
        /// L'app n'a pas répondu.
        case unknown
    }

    /// Peut-on sélectionner dans cette ligne ? Sans preuve, seulement dans la première, et sans image (U+FFFC).
    public static func canAim(in line: TextBlock, positions: Positions) -> Bool {
        switch positions {
        case .exact: true
        case .firstLineOnly: line.utf16Range.lowerBound == 0 && !line.text.contains("\u{FFFC}")
        case .unknown: false
        }
    }

    /// La sélection demandée est-elle en place ? Sinon on attend encore : un navigateur la pose en retard, et son texte
    /// peut suivre ses positions. Une app native peut ne pas donner le texte sélectionné : ses positions suffisent.
    public static func selectionIsPlaced(wanted: Range<Int>, original: String, selection: Range<Int>?,
                                         selectedText: String?, isWeb: Bool) -> Bool {
        guard selection == wanted else { return false }
        if wanted.isEmpty || selectedText == original { return true }
        return !isWeb && selectedText?.isEmpty ?? true
    }
}
