/// Ce que Souffle corrige en plus des fautes, au choix (Réglages › Correction). Rien par défaut : un message garde son
/// ton. Chaque choix change la consigne (`CorrectionPrompt`) et lève la garde qui la déferait (`CorrectionRestraint`).
public struct CorrectionExtras: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Majuscules, virgules et point final, même dans un message.
    public static let punctuation = CorrectionExtras(rawValue: 1 << 0)
    /// « j'ai pas » → « je n'ai pas ».
    public static let negation = CorrectionExtras(rawValue: 1 << 1)
}
