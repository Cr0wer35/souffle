import Foundation

/// Mots que Souffle doit écrire exactement : noms propres, marques, jargon.
public enum PersonalDictionary {
    /// Limites de la transcription ElevenLabs en temps réel pour ses « keyterms ».
    public static let maxKeyterms = 50
    public static let maxKeytermLength = 20

    /// Lit la saisie de l'utilisateur : un mot ou une expression par virgule ou par ligne, sans doublon.
    public static func parse(_ input: String) -> [String] {
        var seen = Set<String>()
        return input
            .split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Les mots d'une saisie, devant ceux d'avant ; un mot repris avec une autre casse remplace l'ancien.
    public static func adding(_ input: String, to words: [String]) -> [String] {
        let added = parse(input)
        let replaced = Set(added.map { $0.lowercased() })
        return added + words.filter { !replaced.contains($0.lowercased()) }
    }

    /// Les mots envoyés à la transcription : ceux qui respectent ses limites, dans l'ordre de saisie.
    /// Longueur comptée en points de code (forme composée) : le compte le plus strict, pour qu'aucun terme
    /// ne fasse refuser la connexion, ce qui ferait échouer toutes les dictées.
    public static func keyterms(from words: [String]) -> [String] {
        Array(words.map(\.precomposedStringWithCanonicalMapping)
            .filter { $0.unicodeScalars.count <= maxKeytermLength }
            .prefix(maxKeyterms))
    }
}
