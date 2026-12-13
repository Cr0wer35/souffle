import SouffleCore
import SwiftUI

/// Six mois d'activité, une case par jour : plus le citron est foncé, plus le jour a compté de mots.
struct ActivityCalendarCard: View {
    let calendar: ActivityCalendar
    /// Objectif du jour en mots, pour dire dans la bulle s'il a été atteint.
    let goal: Int
    let hovered: DayKey?
    let shown: Bool
    let onHover: (DayKey?) -> Void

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
                                ForEach(week, id: \.day) { cell in dayCell(cell, leading: index < 6) }
                            }
                            .zIndex(week.contains { $0.day == hovered } ? 1 : 0)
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

    private func dayCell(_ cell: ActivityCalendar.Cell, leading: Bool) -> some View {
        let isHovered = cell.day == hovered
        return RoundedRectangle(cornerRadius: 3)
            .fill(Self.shades[cell.level])
            .overlay(RoundedRectangle(cornerRadius: 3)
                .stroke(isHovered ? Theme.ink : cell.level == 0 ? Theme.border : .clear, lineWidth: isHovered ? 1.5 : 0.5))
            .frame(width: Self.cell, height: Self.cell)
            .overlay(alignment: leading ? .bottomLeading : .bottom) {
                if isHovered {
                    DayBubble(cell: cell, goal: goal)
                        .fixedSize()
                        .offset(y: -Self.cell - 8)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .onHover { inside in
                if inside { onHover(cell.day) } else if hovered == cell.day { onHover(nil) }
            }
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
            Text("Mots par jour\u{00A0}:  moins").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
            ForEach(0..<Self.shades.count, id: \.self) { level in
                RoundedRectangle(cornerRadius: 3).fill(Self.shades[level])
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(level == 0 ? Theme.border : .clear, lineWidth: 0.5))
                    .frame(width: 11, height: 11)
            }
            Text("plus").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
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
}

/// La bulle d'un jour : sa date, ce qui a été dicté, et l'objectif s'il est atteint.
private struct DayBubble: View {
    let cell: ActivityCalendar.Cell
    let goal: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(date).font(AppFont.font(12, .semibold)).foregroundStyle(.white)
            Text(summary).font(AppFont.font(12)).foregroundStyle(.white.opacity(0.8))
            if cell.words >= goal {
                Label("Objectif atteint", systemImage: "checkmark.circle.fill")
                    .font(AppFont.font(11, .semibold)).foregroundStyle(Theme.lime400)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.ink))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    }

    private var date: String {
        let text = cell.day.noon(calendar: .current)
            .formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var summary: String {
        guard cell.words > 0 else { return "Aucune dictée" }
        let words = cell.words == 1 ? "1 mot" : "\(cell.words.formatted(.number.locale(Locale(identifier: "fr_FR")))) mots"
        guard let dictations = cell.dictations else { return words }
        return (dictations == 1 ? "1 dictée" : "\(dictations) dictées") + " · " + words
    }
}
