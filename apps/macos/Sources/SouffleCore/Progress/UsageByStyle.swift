/// À quoi sert Souffle : la part de chaque style d'app (messages, e-mails, prompts, documents…) dans un compteur.
public struct UsageByStyle: Equatable, Sendable {
    public struct Share: Equatable, Sendable {
        public let style: AppStyle
        public let count: Int
        public let percent: Int
    }

    /// Du style le plus utilisé au moins utilisé (à égalité, par nom), sans les styles à zéro ; les pourcentages,
    /// entiers, font 100 tout juste. Vide tant que rien n'a été compté.
    public let shares: [Share]

    /// `counts` : mots ou dictées par style, tels que la progression les garde.
    public init(counts: [AppStyle: Int]) {
        let used = counts.filter { $0.value > 0 }
            .sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }
        let total = used.reduce(0) { $0 + $1.value }
        // Méthode du plus fort reste : chacun reçoit sa part entière, les points manquants vont aux plus forts restes.
        let floors = used.map { $0.value * 100 / total }
        let remainders = used.map { $0.value * 100 % total }
        let bonus = Set(used.indices
            .sorted { (remainders[$0], $1) > (remainders[$1], $0) }
            .prefix(100 - floors.reduce(0, +)))
        shares = used.indices.map {
            Share(style: used[$0].key, count: used[$0].value, percent: floors[$0] + (bonus.contains($0) ? 1 : 0))
        }
    }
}
