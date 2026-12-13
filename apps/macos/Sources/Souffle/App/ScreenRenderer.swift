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
        let account = AccountModel(client: AccountClient(
            server: SouffleAPIClient(api: SouffleAPIRequest(baseURL: SouffleAPIRequest.releaseBaseURL, appVersion: "0.0.0")),
            deviceName: "Mac"
        ))
        let home = HomeModel(history: history, progress: progress, keys: keys, account: account)
        home.animatesReveal = false
        home.offersAccount = true
        for tab in home.visibleTabs + HomeModel.Tab.secondary {
            home.tab = tab
            home.revealedTab = tab
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-\(tab)", to: directory)
        }
        // Les parties de Plume ; Correction allumée, avec des apps d'exemple (rien n'est écrit dans les réglages).
        home.liveCorrectionEnabled = true
        home.correctionApps = ["Mail", "Notes", "Messages", "Terminal"].enumerated().map { index, name in
            RecentApp(bundleID: "com.apple.\(name == "Messages" ? "MobileSMS" : name)", name: name,
                      lastSeen: Date().addingTimeInterval(-Double(index) * 600))
        }
        home.correctionRules = LiveCorrectionAppRules(choices: ["com.apple.mail": .mode(.suggestion),
                                                                "com.apple.mobilesms": .never])
        home.correctionKeptWords = ["Kubernets", "bossé", "ouf"]
        home.tab = .plume
        home.revealedTab = .plume
        for section in PlumeSection.allCases {
            home.plumeSection = section
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-plume-\(section)", to: directory)
        }
        // Plume › Correction défile : son contenu est rendu à part, en entier, à la largeur de la page.
        home.plumeSection = .correction
        try write(CorrectionContent(model: home).frame(width: 868).padding(.horizontal, 44).padding(.vertical, 40)
                      .background(Color.white),
                  name: "home-plume-correction-content", to: directory, width: 956)
        home.plumeSection = .words
        // Barre latérale repliée ; la préférence de l'utilisateur est remise comme elle était.
        let wasCollapsed = home.sidebarCollapsed
        home.tab = .home
        home.revealedTab = .home
        home.sidebarCollapsed = true
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                  name: "home-collapsed", to: directory)
        home.sidebarCollapsed = wasCollapsed
        // ImageRenderer ne dessine pas le contenu d'une ScrollView : les Réglages sont rendus à part. Notetaker éteint
        // sans réunion, éteint avec des réunions gardées (deux que la purge n'a pas pu supprimer), puis allumé (son du
        // Mac qui semble bloqué, 90 jours).
        // Rien n'est écrit dans les préférences.
        let wasEnabled = home.notetakerEnabled
        home.notetakerEnabled = false
        try write(SettingsContent(model: home).frame(width: 700).padding(40).background(Color.white), name: "home-settings-content", to: directory)
        try write(PrivacyContent(model: home).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content", to: directory)
        home.notetakerEnabled = wasEnabled
        let records = MeetingSamples.records()
        let kept = HomeModel(history: history, progress: progress, keys: keys, account: account,
                             storedMeetings: .preview(count: records.count, failure: .purge(failed: 2)))
        kept.notetakerEnabled = false
        kept.offersAccount = true
        kept.meetingRetention = RetentionPolicy(days: 90)
        try write(PrivacyContent(model: kept).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-off-kept", to: directory)
        kept.notetakerEnabled = true
        kept.meetings = MeetingsModel.preview(records)
        kept.systemAudioAccess = .looksBlocked
        try write(SettingsContent(model: kept).frame(width: 700).padding(40).background(Color.white), name: "home-settings-content-meetings", to: directory)
        try write(PrivacyContent(model: kept).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-meetings", to: directory)
        home.revealedTab = .progress
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-content", to: directory)
        // La bulle d'un jour survolé : aujourd'hui.
        home.hoveredActivityDay = DayKey(Date(), calendar: .current)
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-hover", to: directory)
        home.hoveredActivityDay = nil
        try renderRecordingTab(to: directory)
        try renderMeetings(history: history, progress: progress, keys: keys, account: account, to: directory)
        try renderAccount(account, to: directory)
        try renderPalette(history: history, to: directory)
        try renderOnboarding(account, keys: keys, to: directory)
        try renderTrial(home, to: directory)
        try renderSuggestions(to: directory)
    }

    /// Chaque étape, avec la connexion dans ses états : adresse, code attendu, code faux, connecté. Le choix de la touche
    /// n'est pas touché : il écrit dans les réglages.
    private static func renderOnboarding(_ account: AccountModel, keys: APIKeysForm, to directory: URL) throws {
        let onboarding = OnboardingModel(account: account, keys: keys)
        // Tant que Souffle n'a pas de serveur : la première étape demande les clés.
        onboarding.offersAccount = false
        onboarding.step = .signIn
        try write(OnboardingView(model: onboarding), name: "onboarding-1-no-server", to: directory)
        onboarding.offersAccount = true
        for step in OnboardingStep.allCases {
            onboarding.step = step
            try write(OnboardingView(model: onboarding), name: "onboarding-\(step.rawValue + 1)", to: directory)
        }
        onboarding.step = .signIn
        let states: [(String, AccountModel.Phase, SouffleAPIError?)] = [
            ("sending", .sendingLink(email: "claire@exemple.fr"), nil), ("sent", .linkSent(email: "claire@exemple.fr"), nil),
            ("wrong-code", .linkSent(email: "claire@exemple.fr"), .invalidCode), ("signed-in", .signedIn(sampleAccount(daysLeft: 15)), nil),
        ]
        for (name, phase, error) in states {
            account.showForRendering(phase, error: error?.message)
            try write(OnboardingView(model: onboarding), name: "onboarding-1-\(name)", to: directory)
        }
        account.showForRendering(.signedOut)
    }

    /// L'essai dans l'Accueil (12 jours, dernier jour, terminé), la feuille « Essai terminé », et les pages qui changent
    /// avec ses propres clés.
    private static func renderTrial(_ home: HomeModel, to directory: URL) throws {
        func render(_ name: String) throws {
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: name, to: directory)
        }
        home.tab = .home
        home.revealedTab = .home
        for (name, days) in [("trial-12-days", 12), ("trial-last-day", 1), ("trial-over", 0)] {
            home.account.showForRendering(.signedIn(sampleAccount(daysLeft: days)))
            try render("home-\(name)")
            try write(AccountSection(model: home.account).frame(width: 640).padding(40).background(Color.white),
                      name: "account-\(name)", to: directory)
        }
        home.showsTrialOver = true
        try render("home-trial-over-sheet")
        home.showsTrialOver = false
        home.account.showForRendering(.signedOut)

        let own = HomeModel(history: home.history, progress: home.progress,
                            keys: APIKeysForm(transcriptionKey: "sk_example", anthropicKey: "sk-ant-example", areInUse: true),
                            account: home.account)
        own.offersAccount = true
        home.account.showForRendering(.signedIn(sampleAccount(daysLeft: 12)))
        try write(SettingsContent(model: own).frame(width: 700).padding(40).background(Color.white), name: "home-settings-content-own-keys", to: directory)
        try write(PrivacyContent(model: own).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-own-keys", to: directory)
        home.account.showForRendering(.signedOut)
        own.offersAccount = false
        try write(SettingsContent(model: own).frame(width: 700).padding(40).background(Color.white), name: "home-settings-content-no-server", to: directory)
        try write(PrivacyContent(model: own).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-no-server", to: directory)
    }

    private static func sampleAccount(daysLeft: Int) -> Account {
        // Une heure avant la fin du dernier jour compté, pour un nombre stable pendant le rendu.
        Account(email: "claire@exemple.fr", trialEndsAt: Date().addingTimeInterval(Double(daysLeft) * 86_400 - 3_600), plan: "trial")
    }

    /// Le panneau de la correction en direct, avec chacun des deux gestes d'acceptation, et l'avis « Copié ».
    private static func renderSuggestions(to directory: URL) throws {
        let typed = "Bon ben la je suis en train de bossé sur le projet, j’ai fini la partie front et je m’occupe des test demain."
        let corrected = "Bon ben là je suis en train de bosser sur le projet, j’ai fini la partie front et je m’occupe des tests demain."
        let diff = CorrectionDiff(original: typed, corrected: corrected)
        for (hint, name) in [(SuggestionView.AcceptHint.tab, "tab"), (.gesture(.rightOption), "right-option"),
                             (.gesture(.rightCommand), "right-command")] {
            try write(SuggestionView(content: .suggestion(original: typed, changes: diff.changes, hint: hint)),
                      name: "live-correction-suggestion-\(name)", to: directory, width: SuggestionView.maxWidth)
        }
        try write(SuggestionView(content: .notice(LiveCorrectionController.copiedNotice)),
                  name: "live-correction-copied", to: directory, width: SuggestionView.maxWidth)
        try renderUnderlines(to: directory)
    }

    /// Mode « Discrète » sur un champ d'exemple : les mots soulignés, la carte au survol de « envoi », et le flash du
    /// mode sur demande.
    private static func renderUnderlines(to directory: URL) throws {
        let words = "Je lui envoi le dossier demain, et on se voit a midi pour en parler.".split(separator: " ").map(String.init)
        let underlined: Set<Int> = [2, 10]
        let card = SuggestionView(content: .change(from: "envoi", to: "envoie", category: "conjugaison", hint: .tab))
        let sample = VStack(alignment: .leading, spacing: -SuggestionView.shadowMargin + 2) {
            card.fixedSize().offset(x: 40)
            UnderlineSampleField(words: words, marked: underlined, style: .underline)
        }
        .padding(24)
        .background(Color(hex: 0xF4F4F1))
        try write(sample, name: "live-correction-underlines", to: directory, width: 640)
        try write(card, name: "live-correction-hover-card", to: directory, width: SuggestionView.maxWidth)
        let fixed = "Je lui envoie le dossier demain, et on se voit à midi pour en parler.".split(separator: " ").map(String.init)
        try write(UnderlineSampleField(words: fixed, marked: underlined, style: .flash).padding(24).background(Color(hex: 0xF4F4F1)),
                  name: "live-correction-flash", to: directory, width: 640)
    }

    /// L'onglet Réunions, Notetaker allumé, sur les réunions d'exemple : la liste, vide et remplie, et le compte
    /// rendu en une colonne (panneau de transcription fermé, puis ouvert), à la taille minimale de la fenêtre et en
    /// grand (deux colonnes).
    private static func renderMeetings(history: HistoryStore, progress: ProgressStore, keys: APIKeysForm,
                                       account: AccountModel, to directory: URL) throws {
        let large = CGSize(width: 1440, height: 900)
        func render(_ meetings: MeetingsModel, _ name: String, size: CGSize = HomeView.minimumSize) throws {
            let home = HomeModel(history: history, progress: progress, keys: keys, account: account, meetings: meetings)
            home.animatesReveal = false
            home.tab = .meetings
            home.revealedTab = .meetings
            try write(HomeView(model: home).frame(width: size.width, height: size.height), name: name, to: directory)
        }
        try render(.preview([]), "home-meetings-empty")
        let meetings = MeetingsModel.preview(MeetingSamples.records())
        try render(meetings, "home-meetings")
        try render(meetings, "home-meetings-large", size: large)
        if let review = meetings.records.first(where: { $0.notes != nil && !$0.gaps.isEmpty }) {
            meetings.open(review.id)
        }
        try render(meetings, "home-meeting-detail")
        try render(meetings, "home-meeting-detail-large", size: large)
        // Un clic sur l'heure d'une ligne : le passage est mis en valeur, en panneau dans une fenêtre étroite.
        meetings.show(passageAt: 61_000)
        try render(meetings, "home-meeting-detail-transcript")
        try render(meetings, "home-meeting-detail-passage-large", size: large)
        // Notes en cours, puis en échec, sur une réunion sans compte rendu.
        var records = MeetingSamples.records()
        if let index = records.firstIndex(where: { $0.status == .transcribed }) {
            let pending = records[index].id
            let writing = MeetingsModel.preview(records, writing: [pending])
            writing.open(pending)
            try render(writing, "home-meeting-notes-writing")
            records[index].status = .notesFailed
            records[index].notesFailure = "Crédit Anthropic épuisé"
            let failed = MeetingsModel.preview(records)
            failed.open(pending)
            try render(failed, "home-meeting-notes-failed")
            // La même, en cours d'enregistrement : la corbeille attend l'écriture finale.
            records[index].status = .recording
            records[index].notesFailure = nil
            let recording = MeetingsModel.preview(records)
            recording.recordingIDs = [pending]
            recording.open(pending)
            try render(recording, "home-meeting-recording")
        }
    }

    /// Le bord droit d'une réunion : la carte du début d'un appel, puis la languette dans ses états, sur un
    /// fond d'écran neutre, collée à droite.
    private static func renderRecordingTab(to directory: URL) throws {
        let states: [(name: String, phase: RecordingTabModel.Phase, hovered: Bool)] = [
            ("offer", .offer(.meet), false), ("rest", .recording, false), ("hover", .recording, true),
            ("paused", .paused, false), ("saving", .saving, false), ("not-saved", .notSaved, false),
            ("notes-ready", .notesReady(detail: "42 min · 3 actions"), false),
        ]
        for state in states {
            let model = RecordingTabModel()
            model.phase = state.phase
            model.isHovered = state.hovered
            model.recordedSeconds = 724
            let view = RecordingTabView(model: model)
                .padding(.vertical, 40)
                .padding(.leading, 40)
                .background(Color(white: 0.86))
            try write(view, name: "recording-tab-\(state.name)", to: directory)
        }
    }

    /// Réglages › Compte dans chacun de ses états. Les champs de saisie sont des vues AppKit : ImageRenderer les
    /// laisse vides.
    private static func renderAccount(_ account: AccountModel, to directory: URL) throws {
        let sample = sampleAccount(daysLeft: 15)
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
        let palette = PaletteModel(history: history, tabs: { HomeModel.Tab.available(notetaker: false) }) { nil }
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

    /// `width` : largeur proposée, pour un texte qui revient à la ligne comme dans son panneau.
    private static func write<V: View>(_ view: V, name: String, to directory: URL, width: CGFloat? = nil) throws {
        let renderer = ImageRenderer(content: view.environment(\.rendersStillAnimations, true))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: directory.appendingPathComponent("\(name).png"))
    }
}

/// Un champ de texte d'exemple, pour le rendu : les mots `marked` soulignés (ou en flash) par `UnderlineView`, comme
/// la fenêtre des soulignements les dessine au-dessus d'une autre app.
private struct UnderlineSampleField: View {
    let words: [String]
    let marked: Set<Int>
    let style: UnderlineView.Style

    var body: some View {
        HStack(spacing: 4) {
            ForEach(words.indices, id: \.self) { index in
                Text(words[index])
                    .font(AppFont.font(15))
                    .foregroundStyle(Theme.ink)
                    .background {
                        if marked.contains(index), style == .flash { mark }
                    }
                    .overlay {
                        if marked.contains(index), style == .underline { mark }
                    }
            }
        }
        .fixedSize()
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }

    private var mark: some View {
        GeometryReader { geometry in
            UnderlineView(rects: [CGRect(origin: .zero, size: geometry.size)], style: style, size: geometry.size)
        }
    }
}
