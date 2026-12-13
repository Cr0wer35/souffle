import SwiftUI

/// Un titre de partie et son contenu.
struct TitledSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AppFont.font(15, .semibold))
            content
        }
    }
}
