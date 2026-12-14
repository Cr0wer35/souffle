import SouffleCore
import SwiftUI

/// À quoi sert Souffle : la part des dictées par type d'app, en barres.
struct UsageCard: View {
    let usage: UsageByStyle
    let shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Où vous dictez").font(AppFont.font(15, .semibold))
            if usage.shares.isEmpty {
                Text("La répartition apparaîtra après vos prochaines dictées.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(Array(usage.shares.enumerated()), id: \.element.style) { index, share in
                HStack(spacing: 12) {
                    Image(systemName: share.style.symbol).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.lime700).frame(width: 22)
                    Text(share.style.label).font(AppFont.font(13, .medium)).frame(width: 130, alignment: .leading)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.surface)
                            Capsule().fill(index == 0 ? Theme.lime400 : Theme.lime200)
                                .frame(width: shown ? max(10, proxy.size.width * CGFloat(share.percent) / 100) : 10)
                                .animation(Motion.reveal.delay(0.2 + Double(index) * Motion.stagger), value: shown)
                        }
                    }
                    .frame(height: 12)
                    Text("\(share.percent) %").font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText)
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard(cornerRadius: CardCorner.figure)
    }
}

private extension AppStyle {
    var label: String {
        switch self {
        case .message: "Messages"
        case .mail: "E-mails"
        case .document: "Notes et documents"
        case .technical: "Code et IA"
        case .neutral: "Autres apps"
        }
    }

    var symbol: String {
        switch self {
        case .message: "bubble.left.and.bubble.right"
        case .mail: "envelope"
        case .document: "doc.text"
        case .technical: "chevron.left.forwardslash.chevron.right"
        case .neutral: "square.grid.2x2"
        }
    }
}
