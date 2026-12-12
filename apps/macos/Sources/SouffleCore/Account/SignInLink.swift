import Foundation

/// `souffle://signin?token=…` : la page du lien reçu par e-mail rouvre Souffle avec ce jeton.
/// Le jeton suit la règle du serveur (64 chiffres hexadécimaux) : toute autre adresse est ignorée sans appel.
public struct SignInLink: Equatable, Sendable {
    public static let scheme = "souffle"

    public let token: String

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, url.host()?.lowercased() == "signin",
              let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "token" })?.value,
              token.count == 64, token.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        self.token = token
    }
}

/// Le code à 6 chiffres de l'e-mail, tel qu'on le tape ou le colle (« 123 456 », « 123456 »).
public enum SignInCode {
    public static let length = 6

    /// Les chiffres seuls, 6 au plus : ce que le champ garde.
    public static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(length))
    }

    public static func isComplete(_ text: String) -> Bool {
        digits(text).count == length
    }
}
