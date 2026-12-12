import AppKit
import SouffleCore
import SouffleStorage
import SwiftUI

/// Outil de développement : `Souffle --render-screens <dossier>` dessine les écrans principaux en PNG,
/// avec des données d'exemple, sans lire le Trousseau ni demander de permission.
/// Sert à vérifier la mise en page sans lancer l'app.
@MainActor
enum ScreenRenderer {
    static func render(to directory: URL) throws {
        Credentials.disableKeychainForTools()
        AppFont.registerBundledFonts()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let keys = APIKeysForm(transcriptionKey: "sk_example", anthropicKey: "")
        // Fichier et réglages jetables : le rendu ne touche jamais l'historique ni les préférences réels.
        let suite = "souffle-render-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite), defaults: defaults)
        history.keepsText = true
        sampleRecords().forEach(history.append)

        let progress = ProgressStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(suite),
                                     seed: history.records)
        // Adresse qui ne se résout jamais : le rendu ne fait aucun appel, il pose les états à la main.
        let account = AccountModel(client: AccountClient(api: SouffleAPIRequest(baseURL: SouffleAPIRequest.releaseBaseURL,
                                                                                 appVersion: "0.0.0"),
                                                         deviceName: "Mac"))
        let home = HomeModel(history: history, progress: progress, keys: keys, account: account)
        home.animatesReveal = false
        for tab in HomeModel.Tab.allCases {
            home.tab = tab
            home.revealedTab = tab
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-\(tab)", to: directory)
        }
        // Les trois parties de Plume.
        home.tab = .plume
        home.revealedTab = .plume
        for section in PlumeSection.allCases {
            home.plumeSection = section
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-plume-\(section)", to: directory)
        }
        home.plumeSection = .words
        // Barre latérale repliée ; la préférence de l'utilisateur est remise comme elle était.
        let wasCollapsed = home.sidebarCollapsed
        home.tab = .home
        home.revealedTab = .home
        home.sidebarCollapsed = true
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                  name: "home-collapsed", to: directory)
        home.sidebarCollapsed = wasCollapsed
        // ImageRenderer ne dessine pas le contenu d'une ScrollView : les Réglages sont rendus à part.
        try write(SettingsContent(model: home).frame(width: 700).padding(40).background(Color.white), name: "home-settings-content", to: directory)
        try write(PrivacyContent(model: home).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content", to: directory)
        home.revealedTab = .progress
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-content", to: directory)
        // La bulle d'un jour survolé : aujourd'hui.
        home.hoveredActivityDay = DayKey(Date(), calendar: .current)
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-hover", to: directory)
        home.hoveredActivityDay = nil
        try renderAccount(account, to: directory)
        try renderPalette(history: history, to: directory)
        let onboarding = OnboardingModel(keys: keys)
        for step in OnboardingModel.Step.allCases {
            onboarding.step = step
            try write(OnboardingView(model: onboarding), name: "onboarding-\(step.rawValue + 1)", to: directory)
        }
    }

    /// Réglages › Compte dans chacun de ses états. Les champs de saisie sont des vues AppKit : ImageRenderer les
    /// laisse vides.
    private static func renderAccount(_ account: AccountModel, to directory: URL) throws {
        let sample = Account(email: "claire@exemple.fr", trialEndsAt: Date(timeIntervalSince1970: 1_798_365_600), plan: "trial")
        let states: [(String, AccountModel.Phase, String, String, SouffleAPIError?)] = [
            ("signed-out", .signedOut, "", "", nil),
            ("signed-out-error", .signedOut, "claire@exemple.fr", "", .offline),
            ("sending", .sendingLink(email: "claire@exemple.fr"), "claire@exemple.fr", "", nil),
            ("link-sent", .linkSent(email: "claire@exemple.fr"), "", "123", nil),
            ("link-sent-wrong-code", .linkSent(email: "claire@exemple.fr"), "", "123456", .invalidCode),
            ("link-sent-locked", .linkSent(email: "claire@exemple.fr"), "", "123456", .invalidLink),
            ("checking-code", .openingSession(sentTo: "claire@exemple.fr"), "", "123456", nil),
            ("opening-link", .openingSession(sentTo: nil), "", "", nil),
            ("unreachable", .unreachable, "", "", .offline),
            ("signed-in", .signedIn(sample), "", "", nil),
            ("signed-in-friend", .signedIn(Account(email: sample.email, trialEndsAt: sample.trialEndsAt, plan: "friend")), "", "", nil),
            ("leaving", .leaving(sample), "", "", nil),
            ("delete-failed", .signedIn(sample), "", "", .upstreamUnavailable),
        ]
        for (name, phase, email, code, error) in states {
            account.showForRendering(phase, email: email, code: code, error: error?.message)
            try write(AccountSection(model: account).frame(width: 640).padding(40).background(Color.white),
                      name: "account-\(name)", to: directory)
        }
        account.showForRendering(.signedOut)
    }

    /// La recherche partout dans ses trois états : à l'ouverture, avec des résultats, sans rien trouvé.
    private static func renderPalette(history: HistoryStore, to directory: URL) throws {
        let palette = PaletteModel(history: history) { nil }
        let frame = { (model: PaletteModel) in
            PaletteView(model: model).padding(40).background(Color(hex: 0xDCE3EB))
        }
        palette.freeze(query: "", sections: palette.emptySections())
        try write(frame(palette), name: "palette-empty", to: directory)
        let hits = history.records.suffix(3).reversed().map { record in
            SearchHit(target: .dictation(record.id), excerpt: SearchExcerpt(parts: [
                .init("Je te renvoie le "), .init("devis", isHighlighted: true), .init(" signé demain matin."),
            ]))
        }
        palette.freeze(query: "devis", sections: palette.resultSections(SearchResults(dictations: Array(hits)), query: "devis"))
        try write(frame(palette), name: "palette-results", to: directory)
        palette.freeze(query: "facture janvier", sections: [])
        try write(frame(palette), name: "palette-nothing", to: directory)
    }

    private static func sampleRecords() -> [DictationRecord] {
        let apps = ["Mail", "Slack", "Notes", "Messages", "Notion"]
        // Du plus ancien au plus récent, comme l'historique réel.
        return (0..<24).reversed().map { index in
            DictationRecord(
                date: Date().addingTimeInterval(-Double(index) * 9_000),
                appName: apps[index % apps.count],
                words: [12, 48, 7, 31, 22, 64, 15][index % 7],
                latencyMs: [620, 840, 710, 1_050, 560][index % 5],
                speakingMs: [5_000, 19_000, 3_500, 12_000, 9_000, 25_000, 6_000][index % 7],
                text: ["Je te renvoie le devis signé demain matin.", "On décale le point à jeudi 14 h ?",
                       "Penser à relancer Claire pour la maquette.", "Merci, c’est parfait de mon côté."][index % 4]
            )
        }
    }

    private static func write<V: View>(_ view: V, name: String, to directory: URL) throws {
        let renderer = ImageRenderer(content: view.environment(\.rendersStillAnimations, true))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
