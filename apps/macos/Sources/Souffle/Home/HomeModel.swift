import Foundation
import Observation
import SouffleCore

/// État de la fenêtre principale.
@MainActor
@Observable
final class HomeModel {
    enum Tab: CaseIterable {
        case home, history, meetings, progress, plume, settings, privacy

        /// Onglets du bas de la barre latérale.
        static let secondary: [Tab] = [.settings, .privacy]

        /// Les onglets qui existent : Réunions seulement Notetaker allumé. Seule source pour la barre latérale et la
        /// palette (⌘K), jamais `allCases`.
        static func available(notetaker: Bool) -> [Tab] {
            allCases.filter { $0 != .meetings || notetaker }
        }

        var title: String {
            switch self {
            case .home: "Accueil"
            case .history: "Historique"
            case .meetings: "Réunions"
            case .progress: "Progression"
            case .plume: "Plume"
            case .settings: "Réglages"
            case .privacy: "Confidentialité"
            }
        }

        /// Icône animée de l'onglet : le trait seul au repos, la pièce citron entre à la sélection.
        var icon: SouffleAnimation {
            switch self {
            case .home: .iconHome
            case .history: .iconHistory
            case .meetings: .iconMeetings
            case .progress: .iconInsights
            case .plume: .iconStyle
            case .settings: .iconSettings
            case .privacy: .iconPrivacy
            }
        }
    }

    var tab: Tab = .home
    /// Partie ouverte de la page Plume : vos mots, vos raccourcis, votre ton.
    var plumeSection: PlumeSection = .words
    /// Onglet ouvert des Réglages.
    var settingsSection: SettingsSection = .dictation
    /// Ligne survolée : sa bulle de nom s'affiche quand la barre est repliée.
    var hoveredRow: String?
    /// Jour survolé dans le calendrier d'activité : sa bulle s'affiche aussitôt.
    var hoveredActivityDay: DayKey?
    /// Barre latérale repliée en icônes ; retenu d'un lancement à l'autre.
    var sidebarCollapsed = UserDefaults.standard.bool(forKey: "sidebarCollapsed") {
        didSet { UserDefaults.standard.set(sidebarCollapsed, forKey: "sidebarCollapsed") }
    }
    /// Onglet dont le contenu est révélé (animation d'arrivée) ; nil le temps de rejouer l'animation.
    var revealedTab: Tab?
    /// Faux pour le rendu des écrans en image : le contenu est montré tout de suite.
    @ObservationIgnored var animatesReveal = true
    let history: HistoryStore
    let progress: ProgressStore
    let historyBrowser = HistoryBrowser()
    /// L'onglet Réunions ; nil quand le Notetaker est éteint (drapeau `notetakerEnabled`).
    var meetings: MeetingsModel?
    /// Réglages › Réunions. Changés par `setNotetaker` et `setMeetingRetention`, jamais directement : le rendu des
    /// écrans en image les pose sans rien écrire dans les préférences.
    var notetakerEnabled = Preferences.notetakerEnabled
    var meetingRetention = Preferences.meetingRetention
    var recordingTabSize = Preferences.recordingTabSize
    /// Relu à chaque affichage des Réglages : les enregistrements le mettent à jour (aucune API ne le donne, T2).
    var systemAudioAccess = Preferences.systemAudioAccess
    /// Les réunions gardées, Notetaker allumé ou non (Confidentialité, durée de conservation).
    let storedMeetings: StoredMeetings
    @ObservationIgnored var onNotetakerToggle: (Bool) -> Void = { _ in }
    @ObservationIgnored var onRecordingTabSize: (RecordingTabSize) -> Void = { _ in }
    let account: AccountModel
    let feedback: FeedbackModel
    let launchAtLogin = LaunchAtLogin()
    /// Touche maintenue pour dicter ; le moniteur la relit à chaque événement, sans relance.
    var dictationKey = Preferences.dictationKey {
        didSet { Preferences.dictationKey = dictationKey }
    }
    /// fn ouvre aussi un panneau de macOS ; relu par les Réglages à chaque retour dans l'app.
    var globeKeyHasAction = MacKeyboardConflicts.globeKeyHasAction
    var languageCode = Preferences.languageCode {
        didSet { Preferences.languageCode = languageCode }
    }
    var formattingModel = Preferences.formattingModel {
        didSet { Preferences.formattingModel = formattingModel }
    }
    var keepsDictationInClipboard = Preferences.keepsDictationInClipboard {
        didSet { Preferences.keepsDictationInClipboard = keepsDictationInClipboard }
    }
    var mutesWhileDictating = Preferences.mutesWhileDictating {
        didSet { Preferences.mutesWhileDictating = mutesWhileDictating }
    }
    var formatsWithClaude = Preferences.formatsWithClaude {
        didSet { Preferences.formatsWithClaude = formatsWithClaude }
    }
    /// Plume › Mots, du plus récent au plus ancien : la transcription ne prend que les premiers. Comme les raccourcis,
    /// changés par les fonctions qui les enregistrent ; le rendu des écrans les affecte sans toucher aux réglages.
    var dictionaryWords = Preferences.dictionary
    /// Saisie d'un ou plusieurs mots, séparés par des virgules.
    var newWords = ""
    var snippets = Preferences.snippets
    /// Saisie d'un nouveau snippet (pas de @State sans Xcode : l'état vit ici).
    var newSnippetTrigger = ""
    var newSnippetExpansion = ""
    /// Relu à chaque changement de ton pour redessiner Plume › Ton.
    private(set) var tones: [AppStyle: Tone] = Dictionary(uniqueKeysWithValues: AppStyle.tonable.map { ($0, Preferences.tone(for: $0)) })

    /// Correction en direct (Réglages › Correction). Changée par `setLiveCorrectionEnabled`, qui l'enregistre ; le rendu
    /// des écrans l'affecte directement, sans toucher aux réglages.
    var liveCorrectionEnabled = Preferences.liveCorrectionEnabled
    /// Les apps où l'on a tapé récemment, et ce qui s'y applique.
    var correctionApps = Preferences.liveCorrectionRecentApps
    var correctionRules = Preferences.liveCorrectionRules
    var correctionExtras = Preferences.correctionExtras
    /// Lues à chaque demande : rien à prévenir.
    var correctionInstructions = Preferences.correctionInstructions {
        didSet { Preferences.correctionInstructions = correctionInstructions }
    }
    /// La touche choisie ; `correctionGesture` est celle qui sert, jamais la touche de dictée.
    var chosenCorrectionGesture = Preferences.chosenCorrectionGesture
    /// Une autre app a déjà cette combinaison.
    var correctionKeyRefused = false
    var correctionAcceptsTab = !Preferences.liveCorrectionKeyTapDisabled
    let correctionKeyForm = CorrectionKeyForm()
    /// Allume ou éteint Tab, et le retient.
    @ObservationIgnored var onCorrectionTab: (Bool) -> Void = { _ in }
    /// « Mots à laisser tels quels », du plus récent au plus ancien.
    var correctionKeptWords: [String] = LearnedWords().kept.reversed()
    /// Prévient l'app qu'un réglage de la correction en direct a changé.
    @ObservationIgnored var onLiveCorrectionChanged: () -> Void = {}

    /// Célébration montrée par-dessus la fenêtre ; la suivante sort de la file au clic sur « Continuer ».
    var celebration: ProgressStore.Celebration?

    func showNextCelebration() {
        celebration = progress.popCelebration()
    }

    /// Confirmation en cours avant de perdre des données (page Confidentialité).
    var privacyPrompt: PrivacyPrompt?

    /// Fin de l'essai ou de la semaine gratuite, par-dessus la fenêtre.
    let offers: OffersModel
    let billing: BillingModel
    let leaving: LeavingModel

    /// La fin de l'essai, s'il court encore, abonné ou non.
    var trialEnd: Date? {
        guard case .signedIn(let account) = account.phase, account.trialEndsAt > Date() else { return nil }
        return account.trialEndsAt
    }

    /// Ce que le compte permet.
    var plan: AccountPlan {
        guard case .signedIn(let account) = account.phase else { return .other }
        return AccountPlan(account, now: Date())
    }

    /// Reste vrai après les jours de grâce : le compte est alors revenu au gratuit, l'abonnement attend toujours une carte.
    var isCardRefused: Bool {
        switch plan {
        case .trial, .free, .subscriber: billing.billing?.isCardRefused == true
        case .lifetime, .other: false
        }
    }

    var freeWeek: FreeWeek? {
        guard case .free(let week) = plan else { return nil }
        return week
    }

    /// Un clic sur « Réunions » mène toujours à la liste, même depuis une réunion ouverte plus tôt.
    func open(_ tab: Tab) {
        if tab == .meetings { meetings?.backToList() }
        self.tab = tab
    }

    func openSettings(_ section: SettingsSection) {
        settingsSection = section
        tab = .settings
    }

    /// Ouvre la configuration guidée (compte, permissions, essai).
    @ObservationIgnored var openOnboarding: () -> Void = {}
    /// Ouvre une seule de ses étapes, depuis « À découvrir ».
    @ObservationIgnored var openOnboardingStep: (OnboardingStep) -> Void = { _ in }

    private var hasRewritten = Preferences.hasRewritten
    private var discoveriesDismissed = Preferences.discoveriesDismissed
    /// Pour le rendu des écrans : un état posé, sans lire ni écrire les réglages.
    var sampleDiscoveries: Discoveries?
    var discoveries: Discoveries {
        sampleDiscoveries ?? Discoveries(hasRewritten: hasRewritten, correctionOn: liveCorrectionEnabled,
                                         hasMeeting: storedMeetings.count > 0,
                                         hasWords: !dictionaryWords.isEmpty || !snippets.isEmpty, dismissed: discoveriesDismissed,
                                         canRecordMeetings: Preferences.canRecordMacSound)
    }

    func rewroteByVoice() {
        guard !hasRewritten else { return }
        hasRewritten = true
        Preferences.hasRewritten = true
    }

    func dismissDiscoveries() {
        guard sampleDiscoveries == nil, !discoveriesDismissed else { return }
        discoveriesDismissed = true
        Preferences.discoveriesDismissed = true
    }

    func open(_ discovery: Discoveries.Item) {
        switch discovery {
        case .rewrite: openOnboardingStep(.rewrite)
        case .correct: openOnboardingStep(.correct)
        // Notetaker éteint, l'onglet Réunions n'existe pas : c'est dans les Réglages qu'il s'allume.
        case .meeting: if meetings == nil { openSettings(.meetings) } else { open(.meetings) }
        case .words:
            plumeSection = .words
            tab = .plume
        }
    }

    init(history: HistoryStore, progress: ProgressStore, account: AccountModel,
         meetings: MeetingsModel? = nil, storedMeetings: StoredMeetings = .preview(count: 0)) {
        self.history = history
        self.progress = progress
        self.account = account
        feedback = FeedbackModel(account: account)
        let billing = BillingModel(account: account)
        self.billing = billing
        offers = OffersModel(billing: billing)
        leaving = LeavingModel(billing: billing)
        self.meetings = meetings
        self.storedMeetings = storedMeetings
    }

    func setNotetaker(_ enabled: Bool) {
        notetakerEnabled = enabled
        Preferences.notetakerEnabled = enabled
        onNotetakerToggle(enabled)
    }

    func setRecordingTabSize(_ size: RecordingTabSize) {
        recordingTabSize = size
        Preferences.recordingTabSize = size
        onRecordingTabSize(size)
    }

    /// Une durée plus courte qui supprimerait des réunions attend la confirmation (`storedMeetings.pendingRetention`).
    func setMeetingRetention(_ retention: RetentionPolicy) {
        Task { await storedMeetings.choose(retention) { [weak self] in self?.applyMeetingRetention($0) } }
    }

    func applyMeetingRetention(_ retention: RetentionPolicy) {
        storedMeetings.pendingRetention = nil
        meetingRetention = retention
        Preferences.meetingRetention = retention
        storedMeetings.keepPurging()
    }

    /// Onglets du haut de la barre latérale : Réunions seulement quand le Notetaker est allumé.
    var visibleTabs: [Tab] {
        Tab.available(notetaker: meetings != nil).filter { !Tab.secondary.contains($0) }
    }

    var stats: DictationStats {
        DictationStats(records: history.records, now: Date())
    }

    /// Rejoue l'arrivée du contenu de l'onglet courant (changement d'onglet, réouverture de la fenêtre).
    func replayReveal() async {
        guard animatesReveal else {
            revealedTab = tab
            return
        }
        revealedTab = nil
        try? await Task.sleep(for: .milliseconds(40))
        revealedTab = tab
    }

    var insights: DictationInsights {
        DictationInsights(records: history.records, now: Date())
    }

    func addWords() {
        dictionaryWords = PersonalDictionary.adding(newWords, to: dictionaryWords)
        Preferences.dictionary = dictionaryWords
        newWords = ""
    }

    func removeWord(_ word: String) {
        dictionaryWords.removeAll { $0 == word }
        Preferences.dictionary = dictionaryWords
    }

    /// Allumer ou éteindre crée ou défait tout, tout de suite.
    func setLiveCorrectionEnabled(_ enabled: Bool) {
        Preferences.liveCorrectionEnabled = enabled
        liveCorrectionEnabled = enabled
        onLiveCorrectionChanged()
    }

    /// Le mode des apps sans choix propre.
    func setCorrectionDefaultMode(_ mode: CorrectionMode) {
        Preferences.liveCorrectionMode = mode
        correctionRules = Preferences.liveCorrectionRules
        onLiveCorrectionChanged()
    }

    var correctionGesture: CorrectionGesture { .used(chosen: chosenCorrectionGesture, dictationKey: dictationKey) }

    func setCorrectionKey(_ gesture: CorrectionGesture) {
        Preferences.chosenCorrectionGesture = gesture
        chosenCorrectionGesture = gesture
        onLiveCorrectionChanged()
    }

    func setCorrectionTab(_ accepts: Bool) {
        correctionAcceptsTab = accepts
        onCorrectionTab(accepts)
    }

    /// Lu à chaque demande : rien à prévenir.
    func setCorrectionExtra(_ extra: CorrectionExtras, on: Bool) {
        if on { correctionExtras.insert(extra) } else { correctionExtras.remove(extra) }
        Preferences.correctionExtras = correctionExtras
    }

    func setCorrection(_ choice: AppChoice, for app: RecentApp) {
        var choices = Preferences.liveCorrectionAppChoices
        choices[app.bundleID.lowercased()] = choice
        Preferences.liveCorrectionAppChoices = choices
        correctionRules = Preferences.liveCorrectionRules
        onLiveCorrectionChanged()
    }

    /// À l'ouverture de la fenêtre : ce qui a pu changer ailleurs (menu, serveur) est relu.
    func reload() {
        let read = account.refresh()
        Task {
            await read?.value
            await billing.refresh()
        }
        reloadCorrection()
    }

    /// La configuration guidée a pu la changer, fenêtre ouverte comprise.
    func reloadDictationKey() {
        let key = Preferences.dictationKey
        if key != dictationKey { dictationKey = key }
    }

    /// Relu à l'ouverture de la fenêtre, et quand le menu ou la correction elle-même change un choix.
    func reloadCorrection() {
        correctionApps = Preferences.liveCorrectionRecentApps
        correctionRules = Preferences.liveCorrectionRules
        correctionAcceptsTab = !Preferences.liveCorrectionKeyTapDisabled
        correctionKeptWords = LearnedWords().kept.reversed()
    }

    func removeKeptWord(_ word: String) {
        LearnedWords().unkeep(word)
        correctionKeptWords = LearnedWords().kept.reversed()
    }

    /// Effacer l'historique ou ses textes efface aussi les mots appris par la correction : ce sont des mots tapés.
    func eraseLearnedWords() {
        LearnedWords().clear()
        correctionKeptWords = []
    }

    func setTone(_ tone: Tone, for style: AppStyle) {
        Preferences.setTone(tone, for: style)
        tones[style] = tone
    }

    var canAddSnippet: Bool {
        !newSnippetTrigger.trimmingCharacters(in: .whitespaces).isEmpty
            && !newSnippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func addSnippet() {
        guard canAddSnippet else { return }
        snippets.append(Snippet(trigger: newSnippetTrigger.trimmingCharacters(in: .whitespaces),
                                expansion: newSnippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines)))
        Preferences.snippets = snippets
        newSnippetTrigger = ""
        newSnippetExpansion = ""
    }

    func removeSnippet(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        Preferences.snippets = snippets
    }

    /// Les plus récentes d'abord ; 5 tiennent sous l'en-tête sans défilement.
    var recent: [DictationRecord] {
        Array(history.records.suffix(5).reversed())
    }
}
