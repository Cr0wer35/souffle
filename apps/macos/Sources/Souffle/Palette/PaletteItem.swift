import Foundation
import SouffleCore
import SouffleStorage

/// Une ligne de la recherche : ce qu'elle montre et ce que ↩ ouvre.
struct PaletteItem: Identifiable, Equatable {
    enum Target: Equatable {
        case dictation(UUID)
        case page(HomeModel.Tab)
        case plume(PlumeSection)
        case settings(SettingsSection)
        /// Une recherche récente : ↩ la remet dans le champ.
        case recent(String)
    }

    let id: String
    let target: Target
    let symbol: String
    /// Le texte de la ligne, les mots trouvés surlignés.
    let parts: [SearchExcerpt.Part]
    let meta: String
    /// Ce que ⌘↩ copie ; nil : rien à copier.
    let copyText: String?

    static func dictation(_ hit: SearchHit, record: DictationRecord, now: Date = Date()) -> PaletteItem {
        PaletteItem(id: "dictation-\(record.id)", target: .dictation(record.id), symbol: "text.quote",
                    parts: hit.excerpt.parts,
                    meta: [record.appName, Self.when(record.date, now: now)].compactMap { $0 }.joined(separator: " · "),
                    copyText: record.text)
    }

    static func page(_ tab: HomeModel.Tab, parts: [SearchExcerpt.Part]? = nil) -> PaletteItem {
        PaletteItem(id: "page-\(tab)", target: .page(tab), symbol: "arrow.turn.down.right",
                    parts: parts ?? [.init(tab.title)], meta: "", copyText: nil)
    }

    static func plume(_ section: PlumeSection, parts: [SearchExcerpt.Part]? = nil) -> PaletteItem {
        PaletteItem(id: "plume-\(section)", target: .plume(section), symbol: "arrow.turn.down.right",
                    parts: parts ?? [.init("Plume › \(section.title)")], meta: "", copyText: nil)
    }

    static func settings(_ section: SettingsSection) -> PaletteItem {
        PaletteItem(id: "settings-\(section)", target: .settings(section), symbol: "arrow.turn.down.right",
                    parts: [.init("Réglages › \(section.title)")], meta: "", copyText: nil)
    }

    static func recent(_ query: String) -> PaletteItem {
        PaletteItem(id: "recent-\(query)", target: .recent(query), symbol: "clock.arrow.circlepath",
                    parts: [.init(query)], meta: "", copyText: nil)
    }

    /// « aujourd’hui 18:04 », « hier 18:04 », puis « 3 déc. ».
    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "fr_FR")))
        if calendar.isDate(date, inSameDayAs: now) { return "aujourd’hui \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "hier \(time)"
        }
        return date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
    }
}

/// Un groupe de lignes sous son titre (« Dictées », « Pages »…).
struct PaletteSection: Identifiable, Equatable {
    let title: String
    let items: [PaletteItem]
    var id: String { title }
}

/// Les dernières recherches ouvertes, sur ce Mac, seulement quand l'historique garde les textes. Elles peuvent contenir
/// des mots dictés : Confidentialité les compte, et effacer l'historique ou ses textes les efface aussi.
enum RecentSearches {
    private static let key = "paletteRecentSearches"
    private static let limit = 5

    static var all: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func remember(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let kept = [trimmed] + all.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        UserDefaults.standard.set(Array(kept.prefix(limit)), forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
