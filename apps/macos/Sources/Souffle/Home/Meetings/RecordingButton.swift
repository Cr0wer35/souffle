import SwiftUI

/// Commencer ou arrêter un enregistrement depuis l'onglet Réunions : les mêmes gestes que le menu et la languette.
struct RecordingButton: View {
    let meetings: MeetingsModel
    /// Dans un en-tête étroit : « Enregistrer », « Arrêter ».
    var short = false
    var height: CGFloat = 44

    var body: some View {
        Button(action: meetings.canStopRecording ? meetings.stopRecording : meetings.startRecording) {
            Label(title, systemImage: meetings.canStopRecording ? "stop.fill" : "record.circle").lineLimit(1).fixedSize()
        }
        .buttonStyle(PrimaryButtonStyle(accent: true, height: height))
        .disabled(isClosing)
        .opacity(isClosing ? 0.5 : 1)
    }

    /// Arrêté, mais les derniers mots s'écrivent encore.
    private var isClosing: Bool { meetings.isRecording && !meetings.canStopRecording }

    private var title: String {
        if meetings.canStopRecording { return short ? "Arrêter" : "Arrêter l’enregistrement" }
        if isClosing { return short ? "Fin…" : "Fin de la réunion…" }
        return short ? "Enregistrer" : "Enregistrer une réunion"
    }
}
