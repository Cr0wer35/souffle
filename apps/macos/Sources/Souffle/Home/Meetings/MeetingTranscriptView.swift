import SouffleCore
import SwiftUI

/// La transcription d'une réunion : chaque prise de parole avec sa voix (une couleur par personne, un nom donné d'un
/// clic sur « Voix n ») et son heure, et les passages sans transcription (pause, coupure) à leur place. La recherche
/// ne garde que les passages trouvés ; le passage choisi depuis les notes est mis en valeur par un fond.
struct MeetingTranscriptView: View {
    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord

    var body: some View {
        let entries = Self.entries(of: record, matching: meetings.transcriptQuery)
        let highlighted = meetings.highlightedMs.flatMap { Self.entry(at: $0, in: entries) }
        VStack(alignment: .leading, spacing: 14) {
            SearchField(placeholder: "Rechercher dans la transcription", text: $meetings.transcriptQuery,
                        resultCount: meetings.transcriptQuery.isEmpty ? nil : entries.filter(\.isTurn).count)
            if entries.isEmpty {
                Text(record.segments.isEmpty
                     ? "Aucune parole transcrite."
                     : "Aucun passage ne correspond à «\u{00A0}\(meetings.transcriptQuery)\u{00A0}».")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText).padding(.vertical, 8)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollIfLive {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(entries) { entry in
                                row(entry)
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 14)
                                        .fill(entry.id == highlighted ? Theme.lime100 : Color.clear))
                                    .id(entry.id)
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .onAppear { if let highlighted { proxy.scrollTo(highlighted, anchor: .center) } }
                    .onChange(of: highlighted) { _, id in
                        if let id { withAnimation(Motion.reveal) { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: Entry) -> some View {
        switch entry.kind {
        case .turn(let turn):
            HStack(alignment: .top, spacing: 10) {
                VoiceBadge(turn: turn, names: record.speakerNames)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        voice(turn)
                        Text(MeetingClock.label(turn.startMs)).font(AppFont.font(12)).monospacedDigit()
                            .foregroundStyle(Theme.secondaryText)
                    }
                    TurnText(turn: turn).textSelection(.enabled)
                }
                .padding(.top, 5)
                .frame(maxWidth: ReportView.readingWidth, alignment: .leading)
            }
        case .gap(let kind, let lengthMs):
            HStack {
                Spacer()
                Tag(text: "\(kind == .pause ? "pause" : "coupure") · \(Self.length(lengthMs))",
                            style: kind == .pause ? .amber : .neutral,
                            icon: kind == .pause ? .pause : .offline)
                Spacer()
            }
        }
    }

    /// Le nom de la voix ; pour une voix du son du Mac, un clic la nomme pour toute la réunion.
    @ViewBuilder
    private func voice(_ turn: SpeakerTurn) -> some View {
        let color = MeetingColors.voice(source: turn.source, speakerIndex: turn.speakerIndex)
        let label = Text(turn.label(names: record.speakerNames)).font(AppFont.font(13, .semibold)).foregroundStyle(color)
        if turn.source == .system, let speakerIndex = turn.speakerIndex {
            if meetings.namingVoice == speakerIndex {
                TextField("Nom de \(turn.label)", text: $meetings.voiceDraft)
                    .textFieldStyle(.plain)
                    .font(AppFont.font(13, .semibold)).foregroundStyle(color)
                    .frame(maxWidth: 200)
                    .focusedOnAppear {
                        // Une autre voix est peut-être déjà en train d'être nommée.
                        if meetings.namingVoice == speakerIndex { Task { await meetings.commitVoiceName() } }
                    }
                    .onSubmit { Task { await meetings.commitVoiceName() } }
                    .onExitCommand { meetings.namingVoice = nil }
            } else {
                Button { meetings.startNaming(speakerIndex, in: record) } label: { label }
                    .buttonStyle(.plain)
                    .help("Nommer cette voix pour toute la réunion")
            }
        } else {
            label
        }
    }

    // MARK: - Contenu

    struct Entry: Identifiable {
        enum Kind {
            case turn(SpeakerTurn)
            case gap(TranscriptGap.Kind, lengthMs: Int)
        }

        let id: String
        let startMs: Int
        let kind: Kind

        var isTurn: Bool {
            if case .turn = kind { true } else { false }
        }
    }

    /// Prises de parole et trous dans l'ordre du temps. Une pause a un trou par source : elle n'est montrée qu'une
    /// fois. Pendant une recherche, seules les prises de parole trouvées restent.
    /// La prise de parole en cours à `milliseconds` : la dernière commencée avant (l'heure des notes est à la seconde).
    static func entry(at milliseconds: Int, in entries: [Entry]) -> String? {
        entries.last { $0.isTurn && $0.startMs <= milliseconds + 999 }?.id ?? entries.first(where: \.isTurn)?.id
    }

    static func entries(of record: MeetingRecord, matching query: String) -> [Entry] {
        let turns = record.turns.enumerated().map { index, turn in
            Entry(id: "turn-\(index)", startMs: turn.startMs, kind: .turn(turn))
        }
        let needle = MeetingSearch.normalized(query)
        if !needle.isEmpty {
            return turns.filter { entry in
                guard case .turn(let turn) = entry.kind else { return false }
                return [turn.text, turn.label(names: record.speakerNames)].contains { MeetingSearch.normalized($0).contains(needle) }
            }
        }
        var seen = Set<String>()
        let gaps = record.gaps.compactMap { gap -> Entry? in
            let key = gap.kind == .pause ? "pause-\(gap.startMs)-\(gap.endMs)" : "\(gap.source.rawValue)-\(gap.startMs)-\(gap.endMs)"
            guard seen.insert(key).inserted else { return nil }
            return Entry(id: key, startMs: gap.startMs, kind: .gap(gap.kind, lengthMs: gap.endMs - gap.startMs))
        }
        return (turns + gaps).sorted { $0.startMs < $1.startMs }
    }

    /// « 40 s », « 2 min ».
    static func length(_ milliseconds: Int) -> String {
        let seconds = max(1, milliseconds / 1000)
        return seconds < 60 ? "\(seconds) s" : "\(Int((Double(seconds) / 60).rounded())) min"
    }
}
