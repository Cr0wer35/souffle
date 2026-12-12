import Foundation

extension SQLiteConnection {
    /// La seule façon d'ouvrir `souffle.db` : crée le dossier au besoin, ouvre la connexion et amène le fichier à la
    /// dernière version du format. Tout réglage de connexion se fait ici, pour que les trois magasins se comportent
    /// pareil sur le même fichier.
    static func prepared(_ fileURL: URL) throws -> SQLiteConnection {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let connection = try SQLiteConnection(fileURL: fileURL)
        try Schema.prepare(connection)
        return connection
    }
}
