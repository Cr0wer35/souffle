import Foundation

/// Un avis envoyé depuis l'app : `POST /v1/feedback`, ou un e-mail préparé pour qui n'a pas de compte.
/// Ce qui part est là, et nulle part ailleurs : la feuille et la notice de confidentialité le disent.
public struct Feedback: Encodable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Encodable, Sendable {
        case bug, idea, love
    }

    /// Comme le serveur, qui compte en scalaires Unicode.
    public static let maxLength = 2000

    public let kind: Kind
    public let message: String
    public let appVersion: String
    public let osVersion: String

    public init(kind: Kind, message: String, appVersion: String, osVersion: String) {
        self.kind = kind
        self.message = message.trimmingCharacters(in: .whitespacesAndNewlines)
        self.appVersion = appVersion
        self.osVersion = osVersion
    }

    public var isTooLong: Bool { message.unicodeScalars.count > Self.maxLength }
    public var canBeSent: Bool { !message.isEmpty && !isTooLong }

    /// L'e-mail, prêt à partir du logiciel de courrier de la personne.
    public func mail(to address: String) -> URL {
        let subject = switch kind {
        case .bug: "Souffle\u{00A0}: ça ne marche pas"
        case .idea: "Souffle\u{00A0}: une idée"
        case .love: "Souffle\u{00A0}: j’aime bien"
        }
        let body = "\(message)\n\nSouffle \(appVersion), macOS \(osVersion)".replacingOccurrences(of: "\n", with: "\r\n")
        // Encodé à la main : `URLQueryItem` laisse le « + », que des logiciels de courrier lisent comme une espace.
        let allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\0"..."\u{7F}")).union(CharacterSet(charactersIn: "-._~"))
        let encode = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return URL(string: "mailto:\(address)?subject=\(encode(subject))&body=\(encode(body))")!
    }
}
