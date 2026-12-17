/// Où en est l'essai « changez un texte à la voix » : le texte d'exemple a-t-il été réécrit ?
public enum RewriteTrial: Equatable, Sendable {
    case waiting
    case rewritten
    /// Le texte n'était plus sélectionné : ce qu'on a dit s'est ajouté à lui, ou il a été effacé.
    case missed

    public init(sample: String, text: String) {
        if text == sample {
            self = .waiting
        } else {
            self = text.allSatisfy(\.isWhitespace) || text.contains(sample) ? .missed : .rewritten
        }
    }
}
