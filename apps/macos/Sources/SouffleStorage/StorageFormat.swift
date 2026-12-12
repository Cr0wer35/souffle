import Foundation

/// Conversions du format sur disque, communes à toutes les tables.
enum StorageFormat {
    /// Identifiant en minuscules (forme canonique des UUID).
    static func key(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }

    /// Instant en millisecondes entières UTC.
    static func milliseconds(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 * 1000).rounded())
    }

    static func date(_ milliseconds: Int) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}
