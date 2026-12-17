import AppKit
import SwiftUI

struct DraggableAppChip: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 28, height: 28)
            Text("Souffle.app").font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .surfaceCard(cornerRadius: 12)
        .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
        .help("Glissez dans Réglages Système › Confidentialité et sécurité › Accessibilité")
    }
}
