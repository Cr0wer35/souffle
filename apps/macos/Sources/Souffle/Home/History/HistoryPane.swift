import SouffleCore
import SwiftUI

/// Historique : toutes les dictées gardées, par jour, le texte en entier. Recherche sans casse ni accents.
struct HistoryPane: View {
    let model: HomeModel

    var body: some View {
        let browser = Bindable(model.historyBrowser)
        let days = model.historyBrowser.days(from: model.history.records)
        let shown = model.revealedTab == .history
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom, spacing: 16) {
                PaneHeader(title: "Historique", subtitle: "Vos dictées, gardées sur ce Mac.")
                Spacer()
                SearchField(placeholder: "Rechercher dans vos dictées", text: browser.query,
                            resultCount: model.historyBrowser.query.isEmpty ? nil : days.reduce(0) { $0 + $1.records.count })
                    .frame(width: 320)
            }
            .reveal(shown)
            if days.isEmpty {
                emptyState.reveal(shown, order: 1)
            } else {
                ScrollViewReader { proxy in
                    ScrollIfLive {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            ForEach(days) { day in daySection(day) }
                        }
                        .padding(.bottom, 24)
                    }
                    .task(id: model.historyBrowser.revealed) { await scroll(proxy, days: days) }
                }
                .reveal(shown, order: 1)
            }
        }
    }

    /// D'abord le jour (la liste est paresseuse), puis la dictée elle-même.
    private func scroll(_ proxy: ScrollViewProxy, days: [HistoryDays.Day]) async {
        guard let id = model.historyBrowser.revealed,
              let day = days.first(where: { $0.records.contains { $0.id == id } }) else { return }
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(day.id, anchor: .top) }
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(id, anchor: .center) }
    }

    private func daySection(_ day: HistoryDays.Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.title(of: day.day)).font(AppFont.font(12, .semibold)).tracking(1.2)
                .foregroundStyle(Theme.secondaryText)
            VStack(spacing: 0) {
                ForEach(day.records) { record in
                    HistoryRow(record: record, hovered: model.historyBrowser.hovered == record.id,
                               revealed: model.historyBrowser.revealed == record.id) { inside in
                        model.historyBrowser.hovered = inside ? record.id : nil
                    }
                    .id(record.id)
                    if record.id != day.records.last?.id { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .surfaceCard(cornerRadius: 18)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        let message = !model.history.isEnabled
            ? "L’historique est désactivé. Vous pouvez le réactiver dans Confidentialité."
            : model.historyBrowser.query.isEmpty
                ? "Aucune dictée pour l’instant. Maintenez fn dans n’importe quelle app, parlez, relâchez."
                : "Aucune dictée ne correspond à «\u{00A0}\(model.historyBrowser.query)\u{00A0}»."
        Text(message).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).padding(.vertical, 12)
    }

    /// « AUJOURD’HUI », « HIER », puis « MERCREDI 10 DÉCEMBRE » (l'année si ce n'est pas la courante).
    static func title(of day: DayKey) -> String {
        let calendar = Calendar.current
        let today = DayKey(Date(), calendar: calendar)
        if day == today { return "AUJOURD’HUI" }
        if day == today.previous(calendar: calendar) { return "HIER" }
        let date = day.noon(calendar: calendar)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        let format = Date.FormatStyle(date: .complete, time: .omitted).locale(Locale(identifier: "fr_FR"))
        let text = sameYear
            ? date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
            : date.formatted(format)
        return text.uppercased()
    }
}
