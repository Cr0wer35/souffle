import AppKit
import SouffleCore

@MainActor
final class HomeWindowController {
    private let model: HomeModel
    private var window: AppWindow?

    init(history: HistoryStore, progress: ProgressStore, account: AccountModel,
         meetings: MeetingsModel?, storedMeetings: StoredMeetings, openOnboarding: @escaping () -> Void) {
        model = HomeModel(history: history, progress: progress, account: account,
                          meetings: meetings, storedMeetings: storedMeetings)
        model.openOnboarding = openOnboarding
        notetaker(meetings: meetings)
    }

    /// Réglages › Correction a changé un réglage de la correction en direct.
    var onLiveCorrectionChanged: () -> Void {
        get { model.onLiveCorrectionChanged }
        set { model.onLiveCorrectionChanged = newValue }
    }

    /// Proposée pendant la configuration guidée.
    func turnOnCorrection() {
        model.setLiveCorrectionEnabled(true)
    }

    /// Une étape de la configuration guidée, ouverte depuis « À découvrir ».
    func onboardingStep(_ open: @escaping (OnboardingStep) -> Void) {
        model.openOnboardingStep = open
    }

    func rewroteByVoice() {
        model.rewroteByVoice()
    }

    /// La touche de correction : ce que fait l'interrupteur de Tab, et si macOS a refusé la combinaison.
    func correctionTab(_ apply: @escaping (Bool) -> Void) {
        model.onCorrectionTab = apply
    }

    var isCorrectionKeyRefused: Bool {
        get { model.correctionKeyRefused }
        set { model.correctionKeyRefused = newValue }
    }

    /// Un choix de correction ou un mot à laisser tel quel a changé hors de la page (menu, « Ne plus corriger »).
    func liveCorrectionChanged() {
        model.reloadCorrection()
    }

    /// Le Notetaker s'allume ou s'éteint : l'onglet Réunions apparaît ou part.
    func notetaker(meetings: MeetingsModel?) {
        model.meetings = meetings
        meetings?.openReportSettings = { [weak model] in model?.openSettings(.meetings) }
        if meetings == nil, model.tab == .meetings { model.openSettings(.meetings) }
    }

    /// Ce que fait l'interrupteur du Notetaker, dans les Réglages.
    func notetakerToggle(_ toggle: @escaping (Bool) -> Void) {
        model.onNotetakerToggle = toggle
    }

    /// La taille de la languette, choisie dans les Réglages : elle change tout de suite, même pendant un enregistrement.
    func recordingTabSize(_ apply: @escaping (RecordingTabSize) -> Void) {
        model.onRecordingTabSize = apply
    }

    /// Le compte rendu d'une réunion, dans l'onglet Réunions.
    func openMeeting(_ id: UUID) {
        model.meetings?.open(id)
        show(.meetings)
    }

    /// Une dictée vient d'être refusée : la semaine gratuite est utilisée. Le compte est relu avant, pour dire le bon jour.
    func showWeekUsedUp() {
        Task {
            await model.account.refresh()?.value
            await model.billing.refresh()
            show(.home)
            model.offers.open(.weekUsedUp)
        }
    }

    /// De retour de Stripe, par la page qui rouvre Souffle.
    func cameBackFromStripe(_ link: BillingLink) {
        if model.billing.cameBack(link) { return show(model.tab) }
        model.settingsSection = .account
        show(.settings)
    }

    func open(_ target: PaletteItem.Target) {
        switch target {
        case .dictation(let id):
            model.historyBrowser.reveal(id)
            show(.history)
        case .page(let tab):
            model.open(tab)
            show(tab)
        case .plume(let section):
            model.plumeSection = section
            show(.plume)
        case .settings(let section):
            model.settingsSection = section
            show(.settings)
        case .recent:
            break
        }
    }

    func show(_ tab: HomeModel.Tab = .home) {
        model.tab = tab
        model.reloadDictationKey()
        if !(window?.isVisible ?? false) { model.reload() }
        if window == nil {
            window = AppWindow(title: "Souffle", transparentTitlebar: true,
                               resizing: .init(size: HomeView.minimumSize, autosaveName: "SouffleHome"),
                               rootView: HomeView(model: model))
        }
        let wasVisible = window?.isVisible ?? false
        window?.show()
        if !wasVisible { Task { await model.replayReveal() } }
    }
}
