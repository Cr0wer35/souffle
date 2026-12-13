import Foundation
import SouffleStorage

/// `souffle.db`, le fichier SQLite de Souffle (dictées, réunions, index de recherche) : le seul endroit qui donne son
/// chemin. Il est d'abord ouvert, et migré, par l'historique au lancement (`AppDelegate.history`, avant tout le reste) ;
/// la recherche et les réunions le trouvent ensuite à jour. `Schema` relit de toute façon la version sous le verrou
/// d'écriture : deux ouvertures simultanées ne migrent jamais deux fois.
enum SouffleDatabase {
    /// ~/Library/Application Support/Souffle : aussi le dossier de l'ancien `history.json` et de `progress.json`.
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Souffle", isDirectory: true)
    }

    static func fileURL(in directory: URL = defaultDirectory) -> URL {
        directory.appendingPathComponent("souffle.db")
    }

    /// Les réunions du Notetaker, sur leur propre connexion.
    static func meetings(in directory: URL = defaultDirectory) throws -> SQLiteMeetingStore {
        try SQLiteMeetingStore(fileURL: fileURL(in: directory))
    }

    /// La recherche de la palette, sur sa propre connexion.
    static func search(in directory: URL = defaultDirectory) throws -> SouffleSearch {
        try SouffleSearch(fileURL: fileURL(in: directory))
    }
}
