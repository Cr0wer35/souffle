import SwiftUI

/// Un titre de partie et son contenu.
struct TitledSection<Content: View>: View {
    let title: String
    let icon: LineIcon?
    let content: Content

    init(_ title: String, icon: LineIcon? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let icon { LineIconView(icon: icon, size: 18).foregroundStyle(Theme.lime700) }
                Text(title).font(AppFont.font(15, .semibold))
            }
            content
        }
    }
}
