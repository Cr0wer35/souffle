import AppKit
import SwiftUI

/// Bloc-notes : un endroit où dicter sans destination, gardé sur ce Mac.
struct ScratchpadPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .scratchpad
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                PaneHeader(title: "Bloc-notes", subtitle: "Cliquez dans la page, maintenez fn et parlez. Le texte reste ici.")
                Spacer()
                Button("Tout copier") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.scratchpad, forType: .string)
                }
                .disabled(model.scratchpad.isEmpty)
                Button("Effacer") { model.scratchpad = "" }
                    .disabled(model.scratchpad.isEmpty)
            }
            .reveal(shown)
            TextEditor(text: $model.scratchpad)
                .font(AppFont.font(15))
                .scrollContentBackground(.hidden)
                .padding(14)
                .surfaceCard()
                .reveal(shown, order: 1)
        }
    }
}
