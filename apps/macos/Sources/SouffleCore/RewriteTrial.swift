/// Où en est l'essai « changez un texte à la voix ». Le texte seul ne dit pas s'il a été réécrit : des mots ajoutés au milieu,
/// ou tapés, le changent aussi. C'est la dictée qui le dit (`rewrote`), juste avant que le texte collé arrive.
public enum RewriteTrial: Equatable, Sendable {
    case waiting
    case rewritten
    /// Le texte a changé autrement.
    case missed

    public init(sample: String, text: String, rewrote: Bool) {
        if text == sample {
            self = .waiting
        } else {
            self = rewrote && !text.allSatisfy(\.isWhitespace) ? .rewritten : .missed
        }
    }
}
