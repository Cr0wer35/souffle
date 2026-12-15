import Foundation

/// Un avis envoyé depuis l'app : `POST /v1/feedback`, ou un e-mail préparé pour qui n'a pas de compte.
/// Ce qui part est là, et nulle part ailleurs : la feuille et la notice de confidentialité le disent.
public struct Feedback: Encodable, Equatable, Sendable {
    public enum Kind: String, Encodable, Sendable {
        case bug, idea, love
        /// « Cette dictée est fausse », depuis une ligne de l'historique : le seul avis qui porte des textes dictés.
        case dictation

        /// Ce qu'on choisit en haut de la feuille.
        public static let offered: [Kind] = [.bug, .idea, .love]
    }

    /// Comme le serveur, qui compte en scalaires Unicode.
    public static let maxLength = 2000

    /// Comme le serveur, pour chaque texte d'une dictée.
    static let dictationMaxLength = 20_000

    public let kind: Kind
    /// Absent pour une dictée : ce qui aurait dû être écrit est dans `expected`.
    public let message: String?
    public let heard: String?
    public let written: String?
    public let expected: String?
    public let appVersion: String
    public let osVersion: String
    /// Sans compte seulement : l'adresse où répondre, si la personne la donne.
    public private(set) var replyTo: String?

    public init(kind: Kind, message: String, appVersion: String, osVersion: String) {
        self.kind = kind
        self.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        (heard, written, expected) = (nil, nil, nil)
        self.appVersion = appVersion
        self.osVersion = osVersion
    }

    /// Une dictée fausse. `expected` peut rester vide : les deux autres textes disent souvent déjà tout.
    public init(heard: String?, written: String, expected: String, appVersion: String, osVersion: String) {
        kind = .dictation
        message = nil
        self.heard = heard
        self.written = written
        let expected = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        self.expected = expected.isEmpty ? nil : expected
        self.appVersion = appVersion
        self.osVersion = osVersion
    }

    /// La même, avec une adresse où répondre ; vide, il n'y en a pas.
    public func replying(to address: String) -> Feedback {
        var feedback = self
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        feedback.replyTo = address.isEmpty ? nil : address
        return feedback
    }

    /// Vérifiée par le serveur ; ici, de quoi ne pas envoyer une faute de frappe évidente.
    public var replyToLooksRight: Bool {
        guard let replyTo else { return true }
        let parts = replyTo.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !replyTo.contains(" ")
    }

    public var isTooLong: Bool { (message ?? expected ?? "").unicodeScalars.count > Self.maxLength }

    public var canBeSent: Bool {
        guard !isTooLong, replyToLooksRight else { return false }
        guard kind == .dictation else { return message?.isEmpty == false }
        return [heard, written].compactMap { $0 }.allSatisfy { $0.unicodeScalars.count <= Self.dictationMaxLength }
    }
}
