import SouffleCore
import SwiftUI

/// En bas de la barre latérale, après l'essai : où en est la semaine gratuite.
struct FreeWeekCard: View {
    let week: FreeWeek
    /// nil tant que rien n'est à vendre.
    let seeOffers: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Formule gratuite").font(AppFont.font(14, .semibold))
            WeekBar(share: Double(week.wordsUsed) / Double(FreeWeek.words)).padding(.top, 10).padding(.bottom, 7)
            Text(week.caption(now: Date())).font(AppFont.font(12)).fixedSize(horizontal: false, vertical: true)
            if let seeOffers {
                Button(action: seeOffers) {
                    Text("Parler sans compter").font(AppFont.font(13, .semibold)).foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.lime950))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 14)
            }
        }
        .foregroundStyle(Theme.lime950)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.lime200))
        .accessibilityElement(children: .contain)
    }
}

private struct WeekBar: View {
    let share: Double

    var body: some View {
        GeometryReader { area in
            Capsule().fill(Color.white)
            Capsule().fill(Theme.lime600).frame(width: area.size.width * min(1, max(0, share)))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
