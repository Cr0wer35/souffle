import Foundation

/// Un fichier `meetings.sqlite` dans un dossier temporaire propre au test, retiré à la fin.
final class TemporaryDatabase {
    let directory: URL
    let fileURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("souffle-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("meetings.sqlite")
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Octets bruts de la base et de son journal WAL (absent : vide), pour chercher ce qui reste lisible.
    func rawBytes() throws -> Data {
        let wal = directory.appendingPathComponent("meetings.sqlite-wal")
        let walBytes = FileManager.default.fileExists(atPath: wal.path) ? try Data(contentsOf: wal) : Data()
        return try Data(contentsOf: fileURL) + walBytes
    }

    func contains(_ marker: String) throws -> Bool {
        try rawBytes().range(of: Data(marker.utf8)) != nil
    }
}
