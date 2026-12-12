import Foundation

/// Les dernières secondes d'audio d'une source (PCM 16 kHz mono 16 bits), pour les renvoyer à une nouvelle session
/// après une coupure, et la position de cet audio dans le flux. Ce qui sort de la fenêtre ne peut plus être renvoyé :
/// c'est le trou que la transcription enregistrera.
public struct ReplayBuffer: Sendable {
    /// 16 000 échantillons de 2 octets par seconde.
    public static let bytesPerMillisecond = 32

    public let capacityMs: Int
    private var chunks: [Data] = []
    private var retainedBytes = 0
    private var totalBytes = 0

    public init(capacityMs: Int = 10_000) {
        self.capacityMs = capacityMs
    }

    /// Position de la fin de l'audio reçu, en millisecondes depuis le début du flux.
    public var endMs: Int { totalBytes / Self.bytesPerMillisecond }

    /// L'audio encore retenu, et la position de son début dans le flux.
    public var retained: (startMs: Int, pcm: Data) {
        ((totalBytes - retainedBytes) / Self.bytesPerMillisecond, chunks.reduce(into: Data()) { $0.append($1) })
    }

    /// Les morceaux les plus anciens sortent quand la fenêtre est pleine ; jamais le dernier.
    public mutating func append(_ pcm: Data) {
        chunks.append(pcm)
        retainedBytes += pcm.count
        totalBytes += pcm.count
        let capacity = capacityMs * Self.bytesPerMillisecond
        while chunks.count > 1, retainedBytes - chunks[0].count >= capacity {
            retainedBytes -= chunks.removeFirst().count
        }
    }
}
