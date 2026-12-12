import Foundation

/// Une confirmation avant de perdre des données : rien ne s'efface sur un seul clic.
/// Chaque cas dit ce qui sera perdu, en nombre, et ce qui est gardé.
enum PrivacyPrompt: Identifiable, Equatable {
    /// Couper l'historique alors qu'il contient des dictées : arrêter seulement, ou arrêter et effacer.
    case stopHistory(count: Int)
    case clearHistory(count: Int)
    /// Ne plus garder le texte alors que des textes sont gardés : garder les anciens, ou les effacer.
    case stopTexts(count: Int)
    case resetProgress

    var id: String {
        switch self {
        case .stopHistory: "stop-history"
        case .clearHistory: "clear-history"
        case .stopTexts: "stop-texts"
        case .resetProgress: "reset-progress"
        }
    }

    var title: String {
        switch self {
        case .stopHistory: "Ne plus garder l’historique ?"
        case .clearHistory(let count): "Effacer \(Self.dictations(count)) ?"
        case .stopTexts: "Ne plus garder le texte des dictées ?"
        case .resetProgress: "Remettre la progression à zéro ?"
        }
    }

    var message: String {
        switch self {
        case .stopHistory(let count):
            "Les prochaines dictées ne seront plus gardées. Vous pouvez garder les \(Self.dictations(count)) déjà enregistrées, ou les effacer."
        case .clearHistory:
            "Elles ne pourront pas être récupérées. Votre progression et vos badges sont gardés."
        case .stopTexts(let count):
            "Les prochaines dictées seront gardées sans leur texte. Vous pouvez garder le texte des \(Self.dictations(count)) déjà enregistrées, ou l’effacer."
        case .resetProgress:
            "Niveau, série, objectif du jour et badges repartent de zéro. L’historique n’est pas touché."
        }
    }

    static func dictations(_ count: Int) -> String {
        count == 1 ? "1 dictée" : "\(count) dictées"
    }
}
