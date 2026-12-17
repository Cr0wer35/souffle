import Foundation

/// « 0.2.0 » : trois nombres, comparés l'un après l'autre.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let numbers: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
        guard parts.count == 3, numbers.count == 3 else { return nil }
        self.numbers = numbers
    }

    public var description: String { numbers.map(String.init).joined(separator: ".") }

    public static func < (one: AppVersion, other: AppVersion) -> Bool {
        one.numbers.lexicographicallyPrecedes(other.numbers)
    }

    /// La version à proposer d'après `version.json` du site ; nil si l'app est à jour, ou si la réponse ne dit rien de sûr.
    /// « 0.0.0 » est une app de développement, lancée hors de son paquet.
    public static func newer(than current: String, in answer: Data) -> AppVersion? {
        struct Published: Decodable { let version: String? }
        guard let current = AppVersion(current), current.numbers != [0, 0, 0],
              let text = try? JSONDecoder().decode(Published.self, from: answer).version,
              let published = AppVersion(text), published > current else { return nil }
        return published
    }
}
