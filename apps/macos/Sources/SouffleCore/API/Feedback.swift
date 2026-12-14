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

    public var isTooLong: Bool { (message ?? expected ?? "").unicodeScalars.count > Self.maxLength }

    public var canBeSent: Bool {
        guard !isTooLong else { return false }
        guard kind == .dictation else { return message?.isEmpty == false }
        return [heard, written].compactMap { $0 }.allSatisfy { $0.unicodeScalars.count <= Self.dictationMaxLength }
    }

    /// Ce que la personne envoie, en clair.
    private var said: String {
        if let message { return message }
        let texts = [("J’ai dit", heard), ("Souffle a écrit", written), ("Il fallait écrire", expected)]
        return texts.compactMap { title, text in text.map { "\(title)\u{00A0}:\n\($0)" } }.joined(separator: "\n\n")
    }

    /// L'e-mail, prêt à partir du logiciel de courrier de la personne.
    public func mail(to address: String) -> URL {
        let subject = switch kind {
        case .bug: "Souffle\u{00A0}: ça ne marche pas"
        case .idea: "Souffle\u{00A0}: une idée"
        case .love: "Souffle\u{00A0}: j’aime bien"
        case .dictation: "Souffle\u{00A0}: une dictée fausse"
        }
        let body = "\(said)\n\nSouffle \(appVersion), macOS \(osVersion)".replacingOccurrences(of: "\n", with: "\r\n")
        // Encodé à la main : `URLQueryItem` laisse le « + », que des logiciels de courrier lisent comme une espace.
        let allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\0"..."\u{7F}")).union(CharacterSet(charactersIn: "-._~"))
        let encode = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return URL(string: "mailto:\(address)?subject=\(encode(subject))&body=\(encode(body))")!
    }
}
