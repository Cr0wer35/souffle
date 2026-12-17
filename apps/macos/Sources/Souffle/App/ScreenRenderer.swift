import AppKit
import SouffleCore
import SouffleStorage
import SwiftUI

/// Outil de développement : `Souffle --render-screens <dossier>` dessine les écrans principaux en PNG,
/// avec des données d'exemple, sans lire le Trousseau ni demander de permission.
/// Sert à vérifier la mise en page sans lancer l'app.
@MainActor
enum ScreenRenderer {
    /// Une grande fenêtre, à côté de la plus petite permise.
    private static let largeSize = CGSize(width: 1440, height: 900)

    static func render(to directory: URL) throws {
        Credentials.disableKeychainForTools()
        AppFont.registerBundledFonts()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
            server: SouffleAPIClient(api: SouffleAPIRequest(baseURL: URL(string: "https://api.souffle.invalid")!, appVersion: "0.0.0")),
            deviceName: "Mac"
        ))
        let home = HomeModel(history: history, progress: progress, account: account)
        home.animatesReveal = false
        // Jamais les vrais mots de l'utilisateur dans une image.
        (home.dictionaryWords, home.snippets) = ([], [])
        // Tout allumé : la barre latérale est la même sur tous les écrans.
        home.meetings = MeetingsModel.preview(MeetingSamples.records())
        home.notetakerEnabled = true
        home.sampleDiscoveries = sampleDiscoveries(dismissed: true)
        for tab in home.visibleTabs + HomeModel.Tab.secondary {
            home.tab = tab
            home.revealedTab = tab
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-\(tab)", to: directory)
            try write(HomeView(model: home).frame(width: largeSize.width, height: largeSize.height),
                      name: "home-\(tab)-large", to: directory)
        }
        try renderPlume(home, to: directory)
        // Correction allumée, avec des apps d'exemple (rien n'est écrit dans les réglages).
        home.liveCorrectionEnabled = true
        home.correctionApps = ["Mail", "Notes", "Messages", "Terminal"].enumerated().map { index, name in
            RecentApp(bundleID: "com.apple.\(name == "Messages" ? "MobileSMS" : name)", name: name,
                      lastSeen: Date().addingTimeInterval(-Double(index) * 600))
        }
        home.correctionRules = LiveCorrectionAppRules(choices: ["com.apple.mail": .mode(.suggestion),
                                                                "com.apple.mobilesms": .never])
        home.correctionKeptWords = ["Kubernets", "bossé", "ouf", "kiffer", "brainstormer", "ASAP", "Souffle", "déployer", "backlog", "chill"]
        // Réglages barre latérale dépliée (le plus étroit), puis Accueil repliée ; la préférence de l'utilisateur est
        // remise comme elle était.
        let wasCollapsed = home.sidebarCollapsed
        home.sidebarCollapsed = false
        try renderSettings(home, to: directory)
        home.tab = .home
        home.revealedTab = .home
        home.sidebarCollapsed = true
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                  name: "home-collapsed", to: directory)
        // « À découvrir » : un Accueil plus haut, pour la voir en entier avec ce qui la suit ; puis à la plus petite taille.
        home.sidebarCollapsed = false
        home.sampleDiscoveries = sampleDiscoveries(rewritten: true)
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: 860), name: "home-discoveries", to: directory)
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                  name: "home-discoveries-smallest", to: directory)
        home.sampleDiscoveries = sampleDiscoveries(rewritten: true, correctionOn: true, hasWords: true)
        try write(HomeView(model: home).frame(width: largeSize.width, height: largeSize.height), name: "home-discoveries-large", to: directory)
        home.sampleDiscoveries = sampleDiscoveries(dismissed: true)
        home.sidebarCollapsed = wasCollapsed
        // Confidentialité est aussi rendue en entier, sans défiler. Notetaker éteint
        // sans réunion, éteint avec des réunions gardées (deux que la purge n'a pas pu supprimer), puis allumé (son du
        // Mac qui semble bloqué, 90 jours).
        // Rien n'est écrit dans les préférences.
        let wasEnabled = home.notetakerEnabled
        home.notetakerEnabled = false
        try write(PrivacyContent(model: home).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content", to: directory)
        home.notetakerEnabled = wasEnabled
        let records = MeetingSamples.records()
        let kept = HomeModel(history: history, progress: progress, account: account,
                             storedMeetings: .preview(count: records.count, failure: .purge(failed: 2)))
        kept.notetakerEnabled = false
        kept.meetingRetention = RetentionPolicy(days: 90)
        try write(PrivacyContent(model: kept).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-off-kept", to: directory)
        kept.notetakerEnabled = true
        kept.meetings = MeetingsModel.preview(records)
        kept.systemAudioAccess = .looksBlocked
        kept.settingsSection = .meetings
        for style in ReportStyle.allCases {
            kept.meetings?.reportChoice.style = style
            try write(settingsContent(kept), name: "settings-meetings-\(style)-content", to: directory)
        }
        kept.meetings?.reportChoice.style = .standard
        try write(settingsContent(kept), name: "settings-meetings-on-content", to: directory)
        try write(PrivacyContent(model: kept).frame(width: 700).padding(40).background(Color.white), name: "home-privacy-content-meetings", to: directory)
        home.revealedTab = .progress
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-content", to: directory)
        // La bulle d'un jour survolé : aujourd'hui.
        home.hoveredActivityDay = DayKey(Date(), calendar: .current)
        try write(ProgressContent(model: home).frame(width: 780).padding(40).background(Color.white), name: "home-progress-hover", to: directory)
        home.hoveredActivityDay = nil
        try renderRecordingTab(to: directory)
        try renderCallWindow(to: directory)
        try renderMeetings(history: history, progress: progress, account: account, to: directory)
        try renderAccount(account, to: directory)
        try renderPalette(history: history, to: directory)
        try renderOnboarding(account, to: directory)
        try renderTrial(home, to: directory)
        try renderFeedback(home, to: directory)
        try renderSuggestions(to: directory)
    }

    private static func sampleDiscoveries(rewritten: Bool = false, correctionOn: Bool = false, hasWords: Bool = false,
                                          dismissed: Bool = false) -> Discoveries {
        Discoveries(hasRewritten: rewritten, correctionOn: correctionOn, hasMeeting: false, hasWords: hasWords, dismissed: dismissed)
    }

    /// Chaque étape, avec la connexion dans ses états : adresse, code attendu, code faux, connecté. Le choix de la touche
    /// n'est pas touché : il écrit dans les réglages.
    private static func renderOnboarding(_ account: AccountModel, to directory: URL) throws {
        let onboarding = OnboardingModel(account: account)
        for step in OnboardingStep.allCases {
            onboarding.showForRendering(step)
            try writeOnboarding(onboarding, name: "onboarding-\(step.rawValue + 1)", to: directory)
        }
        onboarding.showForRendering(.speak)
        onboarding.showKeyConflictsForRendering(true)
        try writeOnboarding(onboarding, name: "onboarding-4-conflicts", to: directory)
        onboarding.showKeyConflictsForRendering(false)
        onboarding.spokenText = "Bonjour Claire, on se voit demain à 15 h ?"
        try writeOnboarding(onboarding, name: "onboarding-4-written", to: directory)
        onboarding.spokenText = ""
        onboarding.showForRendering(.rewrite)
        onboarding.showRewriteForRendering("Salut Claire, je ne pourrai pas venir demain. On décale la réunion à jeudi ?", rewrote: true)
        try writeOnboarding(onboarding, name: "onboarding-5-rewritten", to: directory)
        onboarding.showRewriteForRendering(OnboardingModel.rewriteSample + " Plus court.", rewrote: false)
        try writeOnboarding(onboarding, name: "onboarding-5-missed", to: directory)
        onboarding.putSampleBack()
        onboarding.showForRendering(.correct)
        onboarding.showCorrectionForRendering(on: true)
        try writeOnboarding(onboarding, name: "onboarding-6-on", to: directory)
        onboarding.showCorrectionForRendering(on: false)
        let states: [(String, AccountModel.Phase, SouffleAPIError?)] = [
            ("sending", .sendingLink(email: "claire@exemple.fr"), nil), ("sent", .linkSent(sampleLink), nil),
            ("wrong-code", .linkSent(sampleLink), .invalidCode), ("signed-in", .signedIn(sampleAccount(daysLeft: 15)), nil),
        ]
        for (name, phase, error) in states {
            account.showForRendering(phase, error: error?.message)
            account.email = name == "sending" ? "claire@exemple.fr" : ""
            onboarding.showForRendering(.signIn, signedIn: name == "signed-in")
            try writeOnboarding(onboarding, name: "onboarding-1-\(name)", to: directory)
        }
        // Connecté : « Comment avez-vous connu Souffle ? » à la dernière étape, rien de choisi, puis « Autre » et ses mots.
        account.showForRendering(.signedIn(sampleAccount(daysLeft: 15)))
        account.email = ""
        onboarding.showForRendering(.done)
        try writeOnboarding(onboarding, name: "onboarding-7-source", to: directory)
        onboarding.showHeardFromForRendering(.other, words: "Un podcast sur la dyslexie")
        try writeOnboarding(onboarding, name: "onboarding-7-source-other", to: directory)
        onboarding.showHeardFromForRendering(nil)
        account.showForRendering(.signedOut)
        account.email = ""
    }

    /// Le bouton de la dernière étape sortait de la fenêtre (17/12) : une étape trop haute arrête le rendu.
    private static func writeOnboarding(_ model: OnboardingModel, name: String, to directory: URL) throws {
        let page = NSHostingController(rootView: OnboardingPage(model: model).frame(width: OnboardingPage.width))
        let height = page.sizeThatFits(in: CGSize(width: OnboardingPage.width, height: 20_000)).height
        guard height <= OnboardingView.size.height else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "\(name): \(height) pt high, the window has \(OnboardingView.size.height)"])
        }
        try write(OnboardingView(model: model), name: name, to: directory)
    }

    /// L'essai dans l'Accueil (12 jours, dernier jour), une version plus récente et la formule gratuite.
    private static func renderTrial(_ home: HomeModel, to directory: URL) throws {
        func render(_ name: String) throws {
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: name, to: directory)
        }
        home.tab = .home
        home.revealedTab = .home
        for (name, days) in [("trial-12-days", 12), ("trial-last-day", 1)] {
            home.account.showForRendering(.signedIn(sampleAccount(daysLeft: days)))
            try render("home-\(name)")
            try write(AccountSection(model: home.account).frame(width: 640).padding(40).background(Color.white),
                      name: "account-\(name)", to: directory)
        }
        UpdateNotice.shared.showForRendering(AppVersion("0.2.0"))
        try render("home-update")
        home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: 420)))
        home.billing.showForRendering(Billing(isOpen: true, lifetimeLeft: 12))
        try render("home-update-free")
        home.sidebarCollapsed = true
        try render("home-update-collapsed")
        home.sidebarCollapsed = false
        UpdateNotice.shared.showForRendering(nil)
        try renderFreePart(home, to: directory)
        home.account.showForRendering(.signedOut)
    }

    /// Le panneau de la correction en direct, avec chacun des deux gestes d'acceptation, et l'avis « Copié ».
    private static func renderSuggestions(to directory: URL) throws {
        let typed = "Bon ben la je suis en train de bossé sur le projet, j’ai fini la partie front et je m’occupe des test demain."
        let corrected = "Bon ben là je suis en train de bosser sur le projet, j’ai fini la partie front et je m’occupe des tests demain."
        let diff = CorrectionDiff(original: typed, corrected: corrected)
        for (hint, name) in [(SuggestionView.AcceptHint.tab, "tab"), (.gesture(.rightOption), "right-option"),
                             (.gesture(.rightCommand), "right-command")] {
            try writePiece(SuggestionView(content: .suggestion(original: typed, changes: diff.changes, hint: hint)),
                      name: "live-correction-suggestion-\(name)", to: directory, width: SuggestionView.maxWidth)
        }
        try writePiece(SuggestionView(content: .notice(LiveCorrectionController.copiedNotice)),
                  name: "live-correction-copied", to: directory, width: SuggestionView.maxWidth)
        try renderSelectionCards(to: directory)
        try renderCorrectionDemo(to: directory)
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
        try writePiece(sample, name: "live-correction-underlines", to: directory, width: 640)
        try writePiece(card, name: "live-correction-hover-card", to: directory, width: SuggestionView.maxWidth)
        let fixed = "Je lui envoie le dossier demain, et on se voit à midi pour en parler.".split(separator: " ").map(String.init)
        try writePiece(UnderlineSampleField(words: fixed, marked: underlined, style: .flash).padding(24).background(Color(hex: 0xF4F4F1)),
                  name: "live-correction-flash", to: directory, width: 640)
    }

    /// L'onglet Réunions, Notetaker allumé, sur les réunions d'exemple : la liste, vide et remplie, et le compte
    /// rendu, les notes et la transcription, à la taille minimale de la fenêtre et en grand (transcription à côté).
    private static func renderMeetings(history: HistoryStore, progress: ProgressStore, account: AccountModel, to directory: URL) throws {
        func render(_ meetings: MeetingsModel, _ name: String, size: CGSize = HomeView.minimumSize) throws {
            let home = HomeModel(history: history, progress: progress, account: account, meetings: meetings)
            home.animatesReveal = false
            home.tab = .meetings
            home.revealedTab = .meetings
            try write(HomeView(model: home).frame(width: size.width, height: size.height), name: name, to: directory)
        }
        try render(.preview([]), "home-meetings-empty")
        let meetings = MeetingsModel.preview(MeetingSamples.records())
        try render(meetings, "home-meetings")
        try render(meetings, "home-meetings-large", size: largeSize)
        if let review = meetings.records.first(where: { $0.notes != nil && !$0.gaps.isEmpty }) {
            meetings.open(review.id)
        }
        try render(meetings, "home-meeting-detail")
        try render(meetings, "home-meeting-detail-large", size: largeSize)
        meetings.show(.userNotes)
        try render(meetings, "home-meeting-detail-notes")
        meetings.show(.questions)
        try render(meetings, "home-meeting-detail-questions")
        if let opened = meetings.openedID { meetings.conversation(of: opened).ask(.typed("Fais-moi un récap de la réunion.")) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        try render(meetings, "home-meeting-detail-question")
        meetings.show(.report)
        try render(meetings, "home-meeting-detail-question-large", size: largeSize)
        // Un clic sur l'heure d'une ligne : le passage est mis en valeur.
        meetings.show(passageAt: 61_000)
        try render(meetings, "home-meeting-detail-transcript")
        try render(meetings, "home-meeting-detail-passage-large", size: largeSize)
        try renderReportStyles(meetings, render: render, to: directory)
        // Notes en cours, puis en échec, sur une réunion sans compte rendu.
        var records = MeetingSamples.records()
        if let index = records.firstIndex(where: { $0.status == .transcribed }) {
            let pending = records[index].id
            let writing = MeetingsModel.preview(records, writing: [pending])
            writing.open(pending)
            try render(writing, "home-meeting-notes-writing")
            let podcast = MeetingSamples.podcastNotes
            let draft = MeetingNotes(title: podcast.title, summary: podcast.summary, openQuestions: podcast.openQuestions,
                                     sections: [podcast.sections[0]])
            let drafting = MeetingsModel.preview(records, writing: [pending], drafts: [pending: draft])
            drafting.open(pending)
            try render(drafting, "home-meeting-notes-drafting")
            (records[index].title, records[index].notes) = (podcast.title, podcast)
            let listened = MeetingsModel.preview(records)
            listened.open(pending)
            try render(listened, "home-meeting-detail-podcast")
            try render(listened, "home-meeting-detail-podcast-large", size: largeSize)
            records[index].notes = nil
            records[index].status = .notesFailed
            records[index].notesFailure = "Crédit Anthropic épuisé"
            let failed = MeetingsModel.preview(records)
            failed.open(pending)
            try render(failed, "home-meeting-notes-failed")
            // La même, en cours d'enregistrement : la corbeille attend l'écriture finale.
            records[index].status = .recording
            records[index].notesFailure = nil
            let recording = MeetingsModel.preview(records)
            recording.recordingChanged(inProgress: [pending], captured: pending)
            recording.open(pending)
            try render(recording, "home-meeting-recording")
        }
    }

    /// Réglages › Compte dans chacun de ses états. Dans l'ordre de la vie d'un compte.
    private static func renderAccount(_ account: AccountModel, to directory: URL) throws {
        let sample = sampleAccount(daysLeft: 15)
        let states: [(String, AccountModel.Phase, String, String, SouffleAPIError?)] = [
            ("signed-out", .signedOut, "", "", nil),
            ("signed-out-error", .signedOut, "claire@exemple.fr", "", .offline),
            ("sending", .sendingLink(email: "claire@exemple.fr"), "claire@exemple.fr", "", nil),
            ("link-sent", .linkSent(sampleLink), "", "123", nil),
            ("link-sent-wrong-code", .linkSent(sampleLink), "", "123456", .invalidCode),
            ("link-sent-locked", .linkSent(sampleLink), "", "123456", .invalidLink),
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
                .init("Je te renvoie les "), .init("photos", isHighlighted: true), .init(" demain matin."),
            ]))
        }
        palette.freeze(query: "photos", sections: palette.resultSections(SearchResults(dictations: Array(hits)), query: "photos"))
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
                text: ["Je te renvoie les photos demain matin.", "On décale le point à jeudi 14 h ?",
                       "Penser à relancer Claire pour la maquette.", "Merci, c’est parfait de mon côté."][index % 4]
            )
        }
    }

    /// Un écran entier, avec ses champs et ses défilements.
    static func write<V: View>(_ view: V, name: String, to directory: URL) throws {
        try save(OffscreenWindow.image(of: view.environment(\.rendersStillAnimations, true)), name: name, to: directory)
    }

    /// Une pièce posée au-dessus des autres apps (panneau, languette), sur fond transparent. `width` : largeur proposée,
    /// pour un texte qui revient à la ligne comme dans son panneau.
    static func writePiece<V: View>(_ view: V, name: String, to directory: URL, width: CGFloat? = nil) throws {
        let renderer = ImageRenderer(content: view.environment(\.rendersStillAnimations, true))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.scale = OffscreenWindow.scale
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        try save(NSBitmapImageRep(cgImage: image), name: name, to: directory)
    }

    static func save(_ image: NSBitmapImageRep, name: String, to directory: URL) throws {
        guard let png = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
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
