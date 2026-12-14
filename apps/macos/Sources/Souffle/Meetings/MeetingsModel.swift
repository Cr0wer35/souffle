import AppKit
import Foundation
import Observation
import SouffleCore
import os

/// État de l'onglet Réunions : les réunions lues dans le stockage, la recherche, le filtre, et le compte rendu
/// ouvert (pas de @State sans Xcode : l'état vit ici).
@MainActor
@Observable
final class MeetingsModel {
    enum Content: Equatable {
        case loading
        /// Le stockage n'a pas pu être lu : rien n'est montré, rien n'est effacé.
        case failed
        /// Les plus récentes d'abord.
        case loaded([MeetingRecord])
    }

    enum Filter: Hashable {
        case all
        case withActions
        case platform(CallPlatform)
    }

    /// Ce que la page d'une réunion montre. Assez large, les questions et la transcription se partagent le côté droit.
    enum Page: Hashable {
        case report
        case userNotes
        case questions
        case transcript

        var isBeside: Bool { self == .questions || self == .transcript }
    }

    /// Les réunions d'un jour, la plus récente d'abord.
    struct Day: Identifiable {
        let day: DayKey
        let meetings: [MeetingRecord]
        var id: DayKey { day }
    }

    private(set) var content: Content = .loading
    var query = ""
    var filter: Filter = .all
    var hovered: UUID?
    /// Compte rendu ouvert ; nil : la liste.
    var openedID: UUID?
    /// Ce que montre une page étroite ; large, les deux derniers choix sont côte à côte.
    private(set) var page = Page.report
    private(set) var mainPage = Page.report
    private(set) var sidePage = Page.questions
    /// Les notes de l'utilisateur, modifiées sur la page.
    let userNotes: UserNoteDrafts
    /// La barre de « Mes notes ».
    let formatting = NotesFormatting()
    /// Partie qu'on vient de copier : sa coche se montre un instant.
    private(set) var justCopied: Page?
    var transcriptQuery = ""
    /// Passage mis en valeur dans la transcription (clic sur l'heure d'une ligne des notes), en ms.
    var highlightedMs: Int?
    /// Titre en cours de modification (nil : pas en modification).
    var titleDraft: String?
    /// Voix en cours de nommage, et le nom tapé.
    var namingVoice: Int?
    var voiceDraft = ""
    /// Réunions dont les notes s'écrivent en ce moment.
    private(set) var notesInProgress: Set<UUID> = []
    /// Ce qui est déjà écrit de chacune, montré à mesure.
    private(set) var drafts: [UUID: MeetingNotes] = [:]
    /// Réunions enregistrées ou en train de se fermer (`MeetingRecorder.meetingsInProgress`) : jusqu'à leur écriture
    /// finale, ni leur corbeille, ni « Supprimer toutes les réunions », ni l'interrupteur du Notetaker.
    private(set) var recordingIDs: Set<UUID> = []
    var isRecording: Bool { !recordingIDs.isEmpty }
    /// La réunion captée ou en pause, celle que « Arrêter » arrête ; nil dès qu'elle se ferme.
    private(set) var capturedID: UUID?
    /// Ce que l'enregistreur a dit en dernier ; `recordingIDs` garde en plus les réunions finies pas encore relues.
    @ObservationIgnored private(set) var inProgress: Set<UUID> = []
    @ObservationIgnored private var recordingChanges = 0
    @ObservationIgnored private var reloadsStarted = 0
    @ObservationIgnored private var reloadsEnded = 0
    @ObservationIgnored private var shownReload = 0
    /// Les gestes du Notetaker, posés par lui.
    @ObservationIgnored var startRecording: () -> Void = {}
    @ObservationIgnored var stopRecording: () -> Void = {}
    /// La petite fenêtre de l'appel, où s'écrivent les notes pendant l'enregistrement.
    @ObservationIgnored var openCallWindow: () -> Void = {}
    /// Le compte rendu voulu pour les prochaines réunions.
    let reportChoice: ReportChoice
    /// Réglages › Réunions, où s'écrivent les consignes.
    @ObservationIgnored var openReportSettings: () -> Void = {}
    /// La recette de la dernière demande, pour « Réessayer ».
    @ObservationIgnored private var requested: [UUID: ReportRecipe] = [:]
    /// Réunion dont la suppression attend une confirmation.
    var pendingDeletion: MeetingRecord?
    /// Dernière écriture refusée par le stockage, montrée sous l'en-tête.
    private(set) var writeError: String?

    /// Ouvre le stockage, ou rend celui déjà ouvert ; un échec laisse l'onglet en « illisible », réessayé à chaque
    /// lecture.
    private let openStore: () throws -> any MeetingStore
    private let notesWriter: WriteNotes
    /// Le dernier paramètre reçoit ce qui est déjà écrit ; nil quand Claude recommence.
    typealias WriteNotes = (UUID, ReportRecipe, @escaping @MainActor (MeetingNotes?) -> Void) async -> Void
    private let conversations: MeetingConversations
    /// L'appel en cours : ses questions se répondent avec ce qui vient d'être dit, pas avec ce que le disque a reçu.
    @ObservationIgnored var liveCall: () -> LiveCall? = { nil }

    init(openStore: @escaping () throws -> any MeetingStore, userNotes: UserNoteDrafts, reportChoice: ReportChoice = .stored(),
         writeNotes: @escaping WriteNotes, answer: @escaping MeetingConversation.Answer) {
        self.reportChoice = reportChoice
        self.openStore = openStore
        conversations = MeetingConversations(openStore: openStore, answer: answer)
        notesWriter = writeNotes
        self.userNotes = userNotes
    }

    /// Rempli tout de suite, sans attendre le stockage : pour le rendu des écrans en image, notes en cours comprises.
    static func preview(_ records: [MeetingRecord], writing: Set<UUID> = [], drafts: [UUID: MeetingNotes] = [:]) -> MeetingsModel {
        let store = InMemoryMeetingStore(records)
        let model = MeetingsModel(openStore: { store }, userNotes: UserNoteDrafts { try await store.saveUserNotes($0, for: $1) },
                                  reportChoice: ReportChoice(style: .standard, instructions: ReportExample.instructions),
                                  writeNotes: { _, _, _ in }, answer: { _, write in
            write(MeetingSamples.mail)
            return .whole
        })
        model.content = .loaded(records.sorted { $0.startedAt > $1.startedAt })
        model.notesInProgress = writing
        model.drafts = drafts
        return model
    }

    func reload() async {
        reloadsStarted += 1
        let reload = reloadsStarted
        defer { reloadsEnded += 1 }
        let read = await readAll()
        // Deux lectures peuvent se croiser : l'ancienne ne remplace jamais la plus récente.
        guard reload > shownReload else { return }
        shownReload = reload
        content = read
        if case .loaded(let records) = read {
            conversations.keep(only: Set(records.map(\.id)).union(recordingIDs).union(inProgress))
        }
    }

    private func readAll() async -> Content {
        do {
            let store = try openStore()
            var records: [MeetingRecord] = []
            for summary in try await store.list() {
                if let record = try await store.load(summary.id) { records.append(record) }
            }
            return .loaded(records)
        } catch {
            Log.meetings.error("Meetings list unreadable: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    /// Le bouton change de sens sous le pointeur : le second clic d'un double-clic ferait l'inverse de ce qui est demandé.
    func toggleRecording() {
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
        capturedID == nil ? startRecording() : stopRecording()
    }

    /// L'enregistrement commence, se ferme ou s'arrête : l'onglet, s'il a déjà été ouvert, le montre. Une réunion finie
    /// ne redevient modifiable qu'une fois relue : ses notes prises pendant l'appel ne sont jamais écrasées.
    func recordingChanged(inProgress: Set<UUID>, captured: UUID?) {
        self.inProgress = inProgress
        recordingIDs.formUnion(inProgress)
        capturedID = captured
        recordingChanges += 1
        let change = recordingChanges
        Task {
            // L'onglet jamais ouvert n'a rien à relire ; en train de s'ouvrir, il a pu lire la réunion avant sa fin.
            if content != .loading || reloadsStarted > reloadsEnded { await reload() }
            if change == recordingChanges { recordingIDs = inProgress }
        }
    }

    /// La transcription de la réunion ouverte, pendant qu'elle s'écrit.
    func refreshOpened() async {
        guard let openedID, let record = try? await openStore().load(openedID),
              let index = records.firstIndex(where: { $0.id == openedID }) else { return }
        var updated = records
        updated[index] = record
        content = .loaded(updated)
    }

    // MARK: - Liste

    var records: [MeetingRecord] {
        if case .loaded(let records) = content { records } else { [] }
    }

    /// Les services présents, pour les filtres : on ne propose pas un filtre qui ne trouverait rien.
    var platforms: [CallPlatform] {
        CallPlatform.allCases.filter { platform in records.contains { $0.platform == platform } }
    }

    /// Réunions retenues par la recherche (titre, transcription, notes ; sans casse ni accents) et le filtre.
    var days: [Day] {
        let needle = MeetingSearch.normalized(query)
        let kept = records.filter { matches(filter, $0) && (needle.isEmpty || contains(needle, $0)) }
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: kept) { DayKey($0.startedAt, calendar: calendar) }
        return byDay.keys.sorted(by: >).map { Day(day: $0, meetings: byDay[$0, default: []].sorted { $0.startedAt > $1.startedAt }) }
    }

    var shownCount: Int {
        days.reduce(0) { $0 + $1.meetings.count }
    }

    /// Les notes de l'utilisateur telles qu'il les voit : modifiées sur la page, la liste n'est pas encore relue.
    private func contains(_ needle: String, _ record: MeetingRecord) -> Bool {
        var shown = record
        shown.userNotes = userNotes.text(of: record)
        return MeetingSearch.texts(of: shown).contains { MeetingSearch.normalized($0).contains(needle) }
    }

    private func matches(_ filter: Filter, _ record: MeetingRecord) -> Bool {
        switch filter {
        case .all: true
        case .withActions: !(record.notes?.actions.isEmpty ?? true)
        case .platform(let platform): record.platform == platform
        }
    }

    // MARK: - Compte rendu

    var opened: MeetingRecord? {
        records.first { $0.id == openedID }
    }

    func open(_ id: UUID) {
        resetPage()
        openedID = id
    }

    func show(_ page: Page) {
        self.page = page
        if page.isBeside { sidePage = page } else { mainPage = page }
    }

    /// Les questions posées sur cette réunion, les mêmes dans la petite fenêtre et sur sa page.
    func conversation(of id: UUID) -> MeetingConversation {
        conversations.conversation(of: id, meeting: { [weak self] in
            self?.meeting(id) ?? .init(turns: [], names: [:], userNotes: "", isLive: false)
        }, outline: { [weak self] in
            .init(isLive: self?.recordingIDs.contains(id) == true || self?.liveCall()?.id == id,
                  written: self?.records.first { $0.id == id }?.notes?.suggestions ?? [])
        })
    }

    private func meeting(_ id: UUID) -> MeetingConversation.Meeting {
        let record = records.first { $0.id == id }
        let names = record?.speakerNames ?? [:]
        if let call = liveCall(), call.id == id {
            return .init(turns: call.turns, names: names, userNotes: call.notes, isLive: true)
        }
        return .init(turns: record?.turns ?? [], names: names, userNotes: record.map(userNotes.text(of:)) ?? "",
                     isLive: recordingIDs.contains(id))
    }

    func backToList() {
        resetPage()
        openedID = nil
    }

    /// Ce qui appartient à une page de compte rendu : rien ne passe à la suivante.
    private func resetPage() {
        (page, mainPage, sidePage) = (.report, .report, .questions)
        justCopied = nil
        Task { await userNotes.flush() }
        transcriptQuery = ""
        highlightedMs = nil
        titleDraft = nil
        namingVoice = nil
    }

    /// Clic sur l'heure d'une ligne des notes : le passage est mis en valeur, dans la transcription.
    func show(passageAt milliseconds: Int) {
        transcriptQuery = ""
        highlightedMs = milliseconds
        show(.transcript)
    }

    func isEmpty(_ page: Page, of record: MeetingRecord) -> Bool {
        switch page {
        case .report, .questions: record.notes?.isBlank ?? true
        case .userNotes: userNotes.text(of: record).isEmpty
        case .transcript: record.segments.isEmpty
        }
    }

    /// La partie qu'on lit, prête pour un mail ou Notion ; les notes de l'utilisateur telles quelles. Les questions ont
    /// leur propre bouton, réponse par réponse : devant elles, c'est le compte rendu.
    func copy(_ page: Page, of record: MeetingRecord) {
        guard !isEmpty(page, of: record) else { return }
        let text = switch page {
        case .report, .questions: MeetingMarkdown.render(record, part: .report)
        case .userNotes: userNotes.text(of: record)
        case .transcript: MeetingMarkdown.render(record, part: .transcript)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        justCopied = page
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            justCopied = nil
        }
    }

    func commitTitle() async {
        guard let draft = titleDraft?.trimmingCharacters(in: .whitespacesAndNewlines), let record = opened else { return }
        titleDraft = nil
        guard !draft.isEmpty, draft != record.title else { return }
        await write { try await $0.rename(record.id, to: draft) }
    }

    func startNaming(_ speakerIndex: Int, in record: MeetingRecord) {
        namingVoice = speakerIndex
        voiceDraft = record.speakerNames[speakerIndex] ?? ""
    }

    /// Le nom vaut pour toute la réunion ; vide, la voix redevient « Voix n ».
    func commitVoiceName() async {
        guard let speakerIndex = namingVoice, let record = opened else { return }
        namingVoice = nil
        let name = voiceDraft
        await write { try await $0.nameSpeaker(speakerIndex, of: record.id, as: name) }
    }

    func toggleAction(at index: Int, of record: MeetingRecord) async {
        guard var notes = record.notes, notes.actions.indices.contains(index) else { return }
        notes.actions[index].done.toggle()
        await write { try await $0.saveNotes(notes, for: record.id) }
    }

    /// Écrit (ou réécrit) le compte rendu ; une seule demande à la fois par réunion. Le résultat, notes ou raison de
    /// l'échec, est relu du stockage. Sans `recipe` : celle qu'on vient de demander, le style d'aujourd'hui, ou celui des
    /// prochaines réunions.
    func writeNotes(for id: UUID, recipe: ReportRecipe? = nil) async {
        guard notesInProgress.insert(id).inserted else { return }
        let shown = records.first { $0.id == id }
        let failed = shown?.notesFailure == nil ? nil : requested[id]
        let recipe = recipe ?? failed ?? shown?.notes.map { reportChoice.recipe(for: $0.recipe.style) } ?? reportChoice.recipe
        requested[id] = recipe
        await userNotes.flush()
        await notesWriter(id, recipe) { [weak self] in self?.drafts[id] = $0 }
        await reload() // avant de retirer le brouillon : le compte rendu prend sa place sans rien effacer
        notesInProgress.remove(id)
        drafts[id] = nil
    }

    /// Montre la réunion dans un autre style : déjà écrit, il revient tout de suite, avec les cases cochées depuis ; sinon il
    /// est demandé. « À ma façon » sans consigne mène là où elles s'écrivent.
    func show(_ style: ReportStyle, of record: MeetingRecord) async {
        let recipe = reportChoice.recipe(for: style)
        if style == .custom, recipe.style != .custom { return openReportSettings() }
        guard recipe != record.notes?.recipe || record.notes?.isBlank == true else { return }
        let written = (try? await openStore().reports(of: record.id))?.first { $0.recipe == recipe && !$0.isBlank }
        guard let written else { return await writeNotes(for: record.id, recipe: recipe) }
        await write { try await $0.saveNotes(written.keepingDone(from: record.notes), for: record.id) }
    }

    func confirmDeletion() async {
        guard let record = pendingDeletion, !recordingIDs.contains(record.id) else { return }
        pendingDeletion = nil
        if openedID == record.id { backToList() }
        await write {
            try await $0.delete(record.id)
            userNotes.forget(record.id) // refusée, la suppression n'efface rien, pas même ce qui n'est pas encore écrit
        }
    }

    /// Écrit, puis relit tout : la liste montre toujours ce que le stockage contient.
    private func write(_ operation: (any MeetingStore) async throws -> Void) async {
        do {
            try await operation(try openStore())
            writeError = nil
        } catch {
            Log.meetings.error("Meeting write refused: \(error.localizedDescription, privacy: .public)")
            writeError = "La modification n’a pas pu être enregistrée. Rien n’a été effacé."
        }
        await reload()
    }
}
