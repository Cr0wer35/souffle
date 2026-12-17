import SouffleCore
import SwiftUI

/// Les deux textes d'une dictée signalée, en entier : rien de dicté ne part sans avoir été montré.
struct HeardAndWritten: View {
    let record: DictationRecord

    var body: some View {
        // Une longue dictée défile, sans pousser les boutons hors de la feuille.
        NoTallerThan(height: 190) {
            ViewThatFits(in: .vertical) {
                sides
                ScrollIfLive { sides }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var sides: some View {
        HStack(alignment: .top, spacing: 18) {
            if let heard = record.heard { side("Vous avez dit", heard, color: Theme.secondaryText) }
            side("Souffle a écrit", record.text ?? "", color: Theme.ink)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }

    private func side(_ title: String, _ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText)
            Text(text).font(AppFont.font(14)).foregroundStyle(color).lineSpacing(3)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// La hauteur de son contenu, plafonnée ; `.frame(maxHeight:)` prendrait toujours tout le plafond.
private struct NoTallerThan: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let full = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? full.width, height: min(full.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
