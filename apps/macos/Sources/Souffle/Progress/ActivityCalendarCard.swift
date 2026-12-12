import SouffleCore
import SwiftUI

/// Six mois d'activité, une case par jour : plus le citron est foncé, plus le jour a compté de mots.
struct ActivityCalendarCard: View {
    let calendar: ActivityCalendar
    let shown: Bool

    private static let cell: CGFloat = 13
    private static let gap: CGFloat = 4
    private static let shades: [Color] = [Theme.surface, Theme.lime100, Theme.lime200, Theme.lime400, Theme.lime600]

    var body: some View {
        let activeDays = calendar.weeks.joined().filter { $0.words > 0 }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activité").font(AppFont.font(15, .semibold))
                Spacer()
                Text(activeDays == 1 ? "1 jour dicté" : "\(activeDays) jours dictés")
                    .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            HStack(alignment: .top, spacing: 8) {
                weekdayLabels
                VStack(alignment: .leading, spacing: 6) {
                    monthLabels
                    HStack(alignment: .top, spacing: Self.gap) {
                        ForEach(Array(calendar.weeks.enumerated()), id: \.offset) { index, week in
                            VStack(spacing: Self.gap) {
                                ForEach(week, id: \.day) { cell in
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Self.shades[cell.level])
                                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(cell.level == 0 ? Theme.border : .clear, lineWidth: 0.5))
                                        .frame(width: Self.cell, height: Self.cell)
                                        .help(Self.tooltip(cell))
                                }
                            }
                            .opacity(shown ? 1 : 0)
                            .animation(Motion.reveal.delay(0.15 + Double(index) * 0.012), value: shown)
                        }
                    }
                }
            }
            legend
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 20)
    }

    /// L, M, V sur les lignes du lundi, du mercredi et du vendredi.
    private var weekdayLabels: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            Color.clear.frame(width: 10, height: 14)
            ForEach(Array(["L", "", "M", "", "V", "", ""].enumerated()), id: \.offset) { _, letter in
                Text(letter).font(AppFont.font(10)).foregroundStyle(Theme.secondaryText).frame(height: Self.cell)
            }
        }
    }

    /// Le nom du mois au-dessus de la semaine où il commence.
    private var monthLabels: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(Array(calendar.weeks.enumerated()), id: \.offset) { index, week in
                Text(Self.monthStart(week, isFirst: index == 0) ?? "")
                    .font(AppFont.font(10)).foregroundStyle(Theme.secondaryText)
                    .fixedSize()
                    .frame(width: Self.cell, height: 14, alignment: .leading)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text("Moins").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
            ForEach(0..<Self.shades.count, id: \.self) { level in
                RoundedRectangle(cornerRadius: 3).fill(Self.shades[level])
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(level == 0 ? Theme.border : .clear, lineWidth: 0.5))
                    .frame(width: 11, height: 11)
            }
            Text("Plus").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
        }
    }

    private static func monthStart(_ week: [ActivityCalendar.Cell], isFirst: Bool) -> String? {
        guard let first = week.first else { return nil }
        let startsMonth = week.contains { $0.day.day == 1 }
        guard startsMonth || isFirst else { return nil }
        let day = week.first { $0.day.day == 1 } ?? first
        return day.day.noon(calendar: .current)
            .formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "fr_FR")))
    }

    private static func tooltip(_ cell: ActivityCalendar.Cell) -> String {
        let date = cell.day.noon(calendar: .current)
            .formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
        return cell.words == 0 ? "\(date) : aucune dictée" : "\(date) : \(cell.words) mots"
    }
}
