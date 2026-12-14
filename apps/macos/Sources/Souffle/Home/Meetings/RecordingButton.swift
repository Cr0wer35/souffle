import SwiftUI

/// Commencer ou arrêter un enregistrement depuis l'onglet Réunions : les mêmes gestes que le menu et la languette.
struct RecordingButton: View {
    let meetings: MeetingsModel
    let height: CGFloat
    /// Sur la page d'une réunion arrêtée dont les derniers mots s'écrivent encore : rien à arrêter ni à commencer ici.
    var isClosing = false

    var body: some View {
        Button(action: meetings.toggleRecording) {
            Label(title, systemImage: isStop ? "stop.fill" : "record.circle").lineLimit(1).fixedSize()
        }
        .buttonStyle(PrimaryButtonStyle(height: height))
        .disabled(isClosing)
        .opacity(isClosing ? 0.5 : 1)
    }

    private var isStop: Bool { isClosing || meetings.capturedID != nil }

    private var title: String {
        if isClosing { return "Fin de la réunion…" }
        return isStop ? "Arrêter" : "Enregistrer"
    }
}
