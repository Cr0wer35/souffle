import CryptoKit
import Foundation

/// Ce qui s'est passé sur ce Mac depuis le dernier envoi, avec l'identifiant tiré à son ouverture : un lot envoyé deux
/// fois ne compte qu'une. Une fois fermé pour l'envoi, il ne change plus. Les apps y sont par leur nom ; elles ne partent
/// qu'en empreintes salées (`body`).
public struct ProgressBatch: Codable, Equatable, Sendable {
    /// Ce que le serveur accepte d'un lot ; la limite des apps tient le corps sous les 64 Ko.
    static let mostDays = 400
    static let mostApps = 500

    public let id: UUID
    /// Le numéro de remise à zéro du compte à l'ouverture du lot ; nil tant qu'il n'est pas connu (le premier lot, ou les
    /// dictées faites juste après une connexion).
    public internal(set) var epoch: Int?
    public private(set) var counts = ProgressCounts.zero
    public private(set) var days: [DayKey: ProgressCounts] = [:]
    public private(set) var styles: [AppStyle: ProgressCounts] = [:]
    /// Les apps nouvelles pour le compte depuis ce Mac.
    public private(set) var apps: Set<String> = []
    public private(set) var badges: [Achievement: Date] = [:]

    public init(id: UUID = UUID(), epoch: Int?) {
        self.id = id
        self.epoch = epoch
    }

    /// Le fichier d'avant les comptes : tout ce qu'il garde devient le premier lot. Un jour actif dont rien n'est connu
    /// part en `[0, 0]`, un jour sans compte des dictées en `[mots, 0]`. Ses jours sont écrits dans `calendar`, celui de
    /// la Région du Mac : ils partent en grégorien, dans l'ère de `now` (elle n'était pas gardée) ; un jour qui ne s'y
    /// convertit pas est laissé seul.
    init(legacy: ProgressSnapshot, id: UUID, writtenIn calendar: Calendar, now: Date) {
        self.init(id: id, epoch: nil)
        counts = ProgressCounts(words: legacy.words, dictations: legacy.dictations)
        let era = calendar.component(.era, from: now)
        let known = legacy.activeDays.union(legacy.wordsByDay.keys).union(legacy.dictationsByDay.keys)
        for written in known {
            guard let day = DayKey(written: written, calendar: calendar, era: era) else { continue }
            let counts = ProgressCounts(words: legacy.wordsByDay[written] ?? 0, dictations: legacy.dictationsByDay[written] ?? 0)
            days[day] = (days[day] ?? .zero) + counts
        }
        let legacyStyles = Set(legacy.wordsByStyle.keys).union(legacy.dictationsByStyle.keys)
        styles = Dictionary(uniqueKeysWithValues: legacyStyles.map {
            ($0, ProgressCounts(words: legacy.wordsByStyle[$0] ?? 0, dictations: legacy.dictationsByStyle[$0] ?? 0))
        })
        apps = legacy.apps
        badges = legacy.unlocked
    }

    public var isEmpty: Bool {
        counts == .zero && days.isEmpty && styles.isEmpty && apps.isEmpty && badges.isEmpty
    }

    /// Une dictée. `app` : nil quand elle est déjà comptée pour ce compte.
    mutating func add(words: Int, app: String?, style: AppStyle, day: DayKey) {
        let dictation = ProgressCounts(words: max(0, words), dictations: 1)
        counts = counts + dictation
        days[day] = (days[day] ?? .zero) + dictation
        styles[style] = (styles[style] ?? .zero) + dictation
        if let app { apps.insert(app) }
    }

    /// Des apps comptées par un autre lot pendant que celui-ci était ouvert.
    mutating func forget(apps counted: Set<String>) {
        apps.subtract(counted)
    }

    /// Les dictées d'un autre lot, ajoutées à celles-ci ; un badge garde sa première date.
    mutating func merge(_ other: ProgressBatch) {
        counts = counts + other.counts
        days.merge(other.days, uniquingKeysWith: +)
        styles.merge(other.styles, uniquingKeysWith: +)
        apps.formUnion(other.apps)
        badges.merge(other.badges, uniquingKeysWith: min)
    }

    mutating func earn(_ badge: Achievement, at date: Date) {
        badges[badge] = date
    }

    /// Fermé pour l'envoi, en lots que le serveur accepte : le premier garde l'identifiant, les compteurs, les styles et
    /// les badges ; les suivants n'ont que des jours et des apps, et un identifiant tiré de celui-ci et de leur place.
    func split() -> [ProgressBatch] {
        let dayChunks = chunks(days.keys.sorted(), of: Self.mostDays)
        let appChunks = chunks(apps.sorted(), of: Self.mostApps)
        return (0..<max(1, dayChunks.count, appChunks.count)).map { index in
            var part = index == 0 ? self : ProgressBatch(id: UUID(hashOf: Data("\(id.uuidString)/\(index)".utf8)), epoch: epoch)
            part.days = Dictionary(uniqueKeysWithValues: (index < dayChunks.count ? dayChunks[index] : []).map { ($0, days[$0] ?? .zero) })
            part.apps = Set(index < appChunks.count ? appChunks[index] : [])
            return part
        }
    }

    /// Ce qui part : des nombres, des jours, des badges datés en RFC 3339, et chaque app en `sha256(sel ‖ nom)`. Un jour,
    /// un style ou un badge que le serveur refuserait est laissé hors du corps (`leftOut` : combien), car un seul ferait
    /// refuser tout le lot ; il quitte ce Mac avec le lot, une fois celui-ci compté. Les mots et les dictées partent
    /// entiers. Les bornes se prennent à l'horloge de ce Mac : fausse, elle peut encore valoir un 400, et le lot est
    /// abandonné.
    func body(epoch: Int, salt: Data, now: Date) -> (body: ProgressBatchBody, leftOut: Int) {
        let bounds = ServerBounds(now: now)
        let days = days.filter { bounds.holds($0.key) }
        let styles = styles.filter { ServerBounds.holds(key: $0.key.rawValue) }
        let badges = badges.filter { ServerBounds.holds(key: $0.key.rawValue) && bounds.holds($0.value) }
        let body = ProgressBatchBody(
            id: id,
            epoch: epoch,
            words: counts.words,
            dictations: counts.dictations,
            days: Dictionary(uniqueKeysWithValues: days.map { ($0.key.description, $0.value) }),
            styles: Dictionary(uniqueKeysWithValues: styles.map { ($0.key.rawValue, $0.value) }),
            apps: apps.map { saltedHash($0, salt: salt) }.sorted(),
            badges: Dictionary(uniqueKeysWithValues: badges.map { ($0.key.rawValue, $0.value.formatted(.iso8601)) })
        )
        let leftOut = (self.days.count - days.count) + (self.styles.count - styles.count) + (self.badges.count - badges.count)
        return (body, leftOut)
    }
}

/// Les jours et les clés que le serveur accepte d'un lot (`apps/api/src/progress/shape.rs`) : des jours UTC du
/// 1er janvier 2020 à aujourd'hui + 2, un badge par le jour UTC de sa date, des clés de 1 à 40 de a-z, 0-9 et -.
/// « Aujourd'hui » est celui de l'horloge de ce Mac ; le serveur prend la sienne.
struct ServerBounds {
    private static let firstDay = DayKey(year: 2020, month: 1, day: 1)
    private static let daysAhead = 2
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private let lastDay: DayKey

    init(now: Date) {
        lastDay = DayKey(now, calendar: Self.utc).run(of: Self.daysAhead + 1).last!
    }

    func holds(_ day: DayKey) -> Bool {
        day.run(of: 1) == [day] && Self.firstDay <= day && day <= lastDay
    }

    func holds(_ date: Date) -> Bool {
        holds(DayKey(date, calendar: Self.utc))
    }

    static func holds(key: String) -> Bool {
        let allowed = { (byte: UInt8) in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || byte == UInt8(ascii: "-")
        }
        return (1...40).contains(key.utf8.count) && key.utf8.allSatisfy(allowed)
    }
}

/// `POST /v1/me/progress/batches`.
public struct ProgressBatchBody: Encodable, Equatable, Sendable {
    public let id: UUID
    public let epoch: Int
    public let words: Int
    public let dictations: Int
    public let days: [String: ProgressCounts]
    public let styles: [String: ProgressCounts]
    public let apps: [String]
    public let badges: [String: String]
}

/// `sha256(salt ‖ texte)` en hexadécimal minuscule : l'empreinte d'une app pour le serveur, celle du numéro du Mac pour
/// ce Mac seul.
func saltedHash(_ text: String, salt: Data) -> String {
    SHA256.hash(data: salt + Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

extension UUID {
    /// Les 16 premiers octets de `sha256(data)`, marqués comme un UUID de version 5 : les mêmes octets, le même
    /// identifiant.
    init(hashOf data: Data) {
        var bytes = Array(SHA256.hash(data: data).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x50
        bytes[8] = bytes[8] & 0x3F | 0x80
        self.init(uuid: bytes.withUnsafeBytes { $0.load(as: uuid_t.self) })
    }
}

private func chunks<Element>(_ items: [Element], of size: Int) -> [[Element]] {
    stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
}
