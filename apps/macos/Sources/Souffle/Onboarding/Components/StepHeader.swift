import AppKit
import SwiftUI

/// Le titre d'une étape et sa phrase. Où on en est se lit dans la barre et les traits, pas une troisième fois ici.
struct StepHeader: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).headline(34).foregroundStyle(Theme.ink)
            Text(text)
                .font(AppFont.font(15))
                .lineSpacing(3)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
        }
    }
}
