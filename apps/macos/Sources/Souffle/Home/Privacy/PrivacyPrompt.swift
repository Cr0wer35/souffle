import Foundation

/// Une confirmation avant de perdre des données : rien ne s'efface sur un seul clic.
/// Chaque cas dit ce qui sera perdu, en nombre, et ce qui est gardé.
enum PrivacyPrompt: Identifiable, Equatable {
    /// Couper l'historique alors qu'il contient des dictées : arrêter seulement, ou arrêter et effacer.
    case stopHistory(count: Int)
    case clearHistory(count: Int)
    /// Ne plus garder le texte alors que des textes sont gardés : garder les anciens, ou les effacer.
    case stopTexts(count: Int)
    /// Gardée avec un compte, elle est remise à zéro sur tous ses Mac ; sinon, elle n'est que sur ce Mac.
    case resetProgress(withAccount: Bool)
    /// Les réunions comptées au clic : exactement celles que la confirmation efface.
    case deleteMeetings(ids: Set<UUID>)

    var id: String {
        switch self {
        case .stopHistory: "stop-history"
        case .clearHistory: "clear-history"
        case .stopTexts: "stop-texts"
        case .resetProgress: "reset-progress"
        case .deleteMeetings: "delete-meetings"
        }
    }

    var title: String {
        switch self {
        case .stopHistory: "Ne plus garder l’historique ?"
        case .clearHistory(let count): "Effacer \(Self.dictations(count)) ?"
        case .stopTexts: "Ne plus garder le texte des dictées ?"
        case .resetProgress: "Remettre la progression à zéro ?"
        case .deleteMeetings(let ids): "Supprimer \(Self.meetings(ids.count)) ?"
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
        case .resetProgress(let withAccount):
            "Niveau, série, objectif du jour et badges repartent de zéro\(withAccount ? ", sur tous vos Mac" : ""). L’historique n’est pas touché."
        case .deleteMeetings:
            "Transcriptions, notes et noms des voix sont effacés de ce Mac et ne pourront pas être récupérés. Vos dictées ne sont pas touchées."
        }
    }

    static func meetings(_ count: Int) -> String {
        count == 1 ? "1 réunion" : "\(count) réunions"
    }

    static func dictations(_ count: Int) -> String {
        count == 1 ? "1 dictée" : "\(count) dictées"
    }
}
