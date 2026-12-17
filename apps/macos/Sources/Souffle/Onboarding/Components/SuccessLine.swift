import SwiftUI

/// À côté du bouton, quand l'essai a marché.
struct SuccessLine: View {
    let words: String

    var body: some View {
        HStack(spacing: 8) {
            CheckBadge()
            Text(words).font(AppFont.font(14, .semibold)).foregroundStyle(Theme.lime700)
        }
        .transition(.opacity)
    }
}
