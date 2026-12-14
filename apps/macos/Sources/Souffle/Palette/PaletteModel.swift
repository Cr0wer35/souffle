import Foundation
import Observation
import SouffleCore
import SouffleStorage

/// La recherche dans tout Souffle : la saisie, les groupes de résultats, la ligne choisie. Les recherches dans `souffle.db`
/// passent hors du fil principal ; une réponse plus ancienne ne remplace jamais une plus récente.
@MainActor
@Observable
final class PaletteModel {
    var query = "" {
        didSet { if query != oldValue { refresh() } }
    }
    private(set) var sections: [PaletteSection] = []
    private(set) var selection = 0
    /// Vrai pendant qu'une recherche tape encore et que rien n'est revenu : on n'affiche pas « Rien pour… » trop tôt.
    private(set) var searching = false

    @ObservationIgnored var onOpen: (PaletteItem.Target) -> Void = { _ in }
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let search: () -> SouffleSearch?
    /// `HomeModel.Tab.available`, relu à chaque ouverture : le Notetaker s'allume et s'éteint sans relance.
    @ObservationIgnored private let tabs: () -> [HomeModel.Tab]
    @ObservationIgnored private var pending: Task<Void, Never>?

    init(history: HistoryStore, tabs: @escaping () -> [HomeModel.Tab], search: @escaping () -> SouffleSearch?) {
        self.history = history
        self.tabs = tabs
        self.search = search
    }

    var items: [PaletteItem] { sections.flatMap(\.items) }
    var selectedItem: PaletteItem? { items.indices.contains(selection) ? items[selection] : nil }

    /// À chaque ouverture : champ vide, récents et pages.
    func reset() {
        pending?.cancel()
        query = ""
        show(emptySections())
    }

    func move(by step: Int) {
        guard !items.isEmpty else { return }
        selection = min(max(selection + step, 0), items.count - 1)
    }

    func select(_ item: PaletteItem) {
        if let index = items.firstIndex(of: item) { selection = index }
    }

    /// ↩ : ouvre la ligne choisie. Une recherche récente remplit le champ au lieu de fermer.
    func open(_ item: PaletteItem? = nil) {
        guard let item = item ?? selectedItem else { return }
        if case .recent(let text) = item.target {
            query = text
            return
        }
        rememberQuery()
        onClose()
        onOpen(item.target)
    }

    /// ⌘↩ : copie le texte de la dictée choisie, puis ferme.
    func copySelection() -> String? {
        guard let text = selectedItem?.copyText else { return nil }
        rememberQuery()
        onClose()
        return text
    }

    /// Rendu des écrans : un état figé, sans recherche.
    func freeze(query: String, sections: [PaletteSection]) {
        self.query = query
        pending?.cancel()
        searching = false
        show(sections)
    }

    // MARK: - Recherche

    private func refresh() {
        pending?.cancel()
        let text = query
        guard !SearchText.words(text).isEmpty else {
            searching = false
            show(emptySections())
            return
        }
        searching = true
        let search = search()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let found: SearchResults
            do {
                found = try await search?.search(text) ?? SearchResults()
            } catch {
                // Jamais le détail : une erreur FTS5 peut citer la saisie.
                Log.search.error("Search failed")
                found = SearchResults()
            }
            guard !Task.isCancelled, let self, self.query == text else { return }
            self.searching = false
            self.show(self.resultSections(found, query: text))
        }
    }

    /// Une recherche peut contenir des mots dictés : gardée seulement si l'historique garde les textes.
    private func rememberQuery() {
        guard history.isEnabled, history.keepsText else { return }
        RecentSearches.remember(query)
    }

    private func show(_ sections: [PaletteSection]) {
        self.sections = sections.filter { !$0.items.isEmpty }
        selection = 0
    }

    func emptySections() -> [PaletteSection] {
        [PaletteSection(title: "Récentes", items: RecentSearches.all.map(PaletteItem.recent)),
         PaletteSection(title: "Aller à", items: tabs().map { PaletteItem.page($0) })]
    }

    func resultSections(_ found: SearchResults, query: String, now: Date = Date()) -> [PaletteSection] {
        let records = Dictionary(history.records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let dictations: [PaletteItem] = found.dictations.compactMap { hit in
            guard case .dictation(let id) = hit.target, let record = records[id] else { return nil }
            return .dictation(hit, record: record, now: now)
        }
        // Les réunions arriveront avec leur onglet (Notetaker, phase 5) : sans lui, ↩ n'aurait nulle part où aller.
        return [PaletteSection(title: "Dictées", items: dictations),
                PaletteSection(title: "Pages", items: pages(matching: query))]
    }

    /// Les onglets, et les parties de Plume et des Réglages trouvées aussi par leurs mots et leurs raccourcis.
    private func pages(matching query: String) -> [PaletteItem] {
        let available = tabs()
        let tabs = available.map { StaticSearchEntry(id: "tab-\($0)", title: $0.title) }
        let plume: [StaticSearchEntry<String>] = PlumeSection.allCases.map { section in
            StaticSearchEntry(id: "plume-\(section)", title: "Plume \(section.title)", keywords: keywords(of: section))
        }
        let sections = SettingsSection.available(account: SouffleServer.isAvailable)
        let settings: [StaticSearchEntry<String>] = sections.map { section in
            StaticSearchEntry(id: "settings-\(section)", title: "Réglages \(section.title)", keywords: section.keywords)
        }
        return StaticSearch.matches(query, in: tabs + plume + settings).compactMap { entry in
            if let tab = available.first(where: { "tab-\($0)" == entry.id }) { return .page(tab) }
            if let section = sections.first(where: { "settings-\($0)" == entry.id }) { return .settings(section) }
            return PlumeSection.allCases.first(where: { "plume-\($0)" == entry.id }).map { .plume($0) }
        }
    }

    private func keywords(of section: PlumeSection) -> [String] {
        switch section {
        case .words: ["dictionnaire"] + Preferences.dictionary
        case .shortcuts: ["snippet"] + Preferences.snippets.map(\.trigger)
        case .tone: ["style", "formel", "décontracté"]
        }
    }
}
