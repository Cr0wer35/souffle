import SouffleCore
import SwiftUI

/// Réunions : même forme que l'Historique (en-tête, recherche, jours), des filtres légers, et le compte rendu
/// d'une réunion à la place de la liste quand on l'ouvre.
struct MeetingsPane: View {
    let model: HomeModel
    let meetings: MeetingsModel

    var body: some View {
        Group {
            if let record = meetings.opened {
                MeetingDetailView(meetings: meetings, record: record, shown: model.revealedTab == .meetings)
            } else {
                list
            }
        }
        .task { await meetings.reload() }
    }

    private var list: some View {
        let shown = model.revealedTab == .meetings
        @Bindable var search = meetings.list
        let days = search.days(of: meetings.records)
        return VStack(alignment: .leading, spacing: PaneLayout.headerSpacing) {
            HStack(alignment: .bottom, spacing: 12) {
                PaneHeader(title: "Réunions", subtitle: "Vos appels, gardés sur ce Mac.")
                Spacer(minLength: 0)
                SearchField(placeholder: "Rechercher une réunion", text: $search.query,
                            resultCount: search.query.isEmpty ? nil : days.reduce(0) { $0 + $1.meetings.count })
                    .frame(minWidth: 180, maxWidth: 320)
                RecordingButton(meetings: meetings, height: 38)
            }
            .reveal(shown)
            if case .loaded(let records) = meetings.content, !records.isEmpty {
                MeetingFilters(meetings: meetings).reveal(shown, order: 1)
            }
            if let writeError = meetings.writeError {
                Text(writeError).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
            }
            Group {
                switch meetings.content {
                case .loading:
                    RowGroup { ForEach(0..<3, id: \.self) { _ in MeetingPlaceholderRow() } }
                case .failed:
                    message("Réunions illisibles. Rien n’a été effacé.")
                case .loaded:
                    if meetings.records.isEmpty {
                        noMeetingYet
                    } else if days.isEmpty {
                        message(nothingFound)
                    } else {
                        ScrollIfLive {
                            LazyVStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
                                ForEach(days) { day in daySection(day) }
                            }
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .reveal(shown, order: 2)
        }
    }

    /// Avant la première réunion : la mascotte et son carnet disent à quoi sert la page. Le bouton est dans l'en-tête.
    private var noMeetingYet: some View {
        VStack(spacing: 10) {
            AnimationView(animation: .mascotWriting, playback: .loop).frame(width: 120, height: 120)
            Text("Pas encore de réunion").headline(22)
            Text("Quand un appel commence, Souffle vous propose de prendre des notes.")
                .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 60)
    }

    private var nothingFound: String {
        meetings.list.query.isEmpty
            ? "Aucune réunion pour ce filtre."
            : "Aucune réunion ne correspond à «\u{00A0}\(meetings.list.query)\u{00A0}»."
    }

    private func daySection(_ day: MeetingsList.Day) -> some View {
        TitledSection(HistoryPane.title(of: day.day)) {
            RowGroup {
                ForEach(day.meetings) { record in
                    MeetingRow(record: record, hovered: meetings.list.hovered == record.id,
                               writingNotes: meetings.notesInProgress.contains(record.id),
                               onHover: { inside in meetings.list.hovered = inside ? record.id : nil },
                               onOpen: { meetings.open(record.id) })
                    if record.id != day.meetings.last?.id { RowDivider() }
                }
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).padding(.vertical, 12)
    }
}

/// Filtres en pastilles claires : toutes, avec actions, puis un par service présent.
private struct MeetingFilters: View {
    let meetings: MeetingsModel

    var body: some View {
        HStack(spacing: 6) {
            chip("Toutes", .all)
            chip("Avec actions", .withActions)
            ForEach(meetings.list.platforms(in: meetings.records), id: \.self) { platform in
                chip(platform.displayName, .platform(platform))
            }
        }
        .animation(.easeOut(duration: 0.15), value: meetings.list.filter)
    }

    private func chip(_ title: String, _ filter: MeetingsList.Filter) -> some View {
        let selected = meetings.list.filter == filter
        return Button { meetings.list.filter = filter } label: {
            Text(title).font(AppFont.font(13, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.lime950 : Theme.secondaryText)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(selected ? Theme.lime200 : Theme.surface))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
