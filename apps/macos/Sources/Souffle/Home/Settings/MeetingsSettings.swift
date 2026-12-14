import SouffleCore
import SwiftUI

/// Réglages › Réunions : l'interrupteur du Notetaker, la taille de la languette, la permission « son du Mac » et la durée de
/// conservation. Allumer ne démarre rien : macOS demande le son du Mac au premier enregistrement (T2, T5).
struct MeetingsSettings: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingGroup {
                SettingToggle(title: "Prendre des notes des réunions (expérimental)", detail: toggleDetail,
                              isOn: Binding(get: { model.notetakerEnabled }, set: { model.setNotetaker($0) }))
                    .disabled(isRecording)
                if model.notetakerEnabled {
                    SettingDivider()
                    SettingRow(title: "Languette pendant l’enregistrement",
                               detail: "Glissez-la sur le bord gauche ou droit. Masquée, il reste le point rouge de la barre des menus.") {
                        TabSizeChoice(selection: model.recordingTabSize) { model.setRecordingTabSize($0) }
                    }
                    SettingDivider()
                    SettingRow(title: "Garder les réunions",
                               detail: "Transcription et notes, sur ce Mac. Aucun enregistrement audio n’est gardé.") {
                        Picker("Garder les réunions", selection: Binding(get: { model.meetingRetention },
                                                                         set: { model.setMeetingRetention($0) })) {
                            ForEach(RetentionPolicy.choices, id: \.days) { Text(Self.label($0)).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200, alignment: .trailing)
                    }
                }
            }
            if model.notetakerEnabled { systemAudioCard }
        }
        .confirmationDialog(retentionTitle, isPresented: retentionPrompt, titleVisibility: .visible,
                            presenting: model.storedMeetings.pendingRetention) { pending in
            Button("Supprimer \(PrivacyPrompt.meetings(pending.count))", role: .destructive) {
                model.applyMeetingRetention(pending.retention)
            }
            Button("Annuler", role: .cancel) { model.storedMeetings.pendingRetention = nil }
        } message: { _ in
            Text("Elles sont effacées de ce Mac tout de suite et ne pourront pas être récupérées.")
        }
    }

    /// « Supprimer 3 réunions de plus de 30 jours ? » : l'ancienne durée reste tant que ce n'est pas confirmé.
    private var retentionTitle: String {
        guard let pending = model.storedMeetings.pendingRetention, let days = pending.retention.days else { return "" }
        let age = days == 365 ? "d’un an" : "de \(days) jours"
        return "Supprimer \(PrivacyPrompt.meetings(pending.count)) de plus \(age)\u{00A0}?"
    }

    private var retentionPrompt: Binding<Bool> {
        Binding(get: { model.storedMeetings.pendingRetention != nil },
                set: { if !$0 { model.storedMeetings.pendingRetention = nil } })
    }

    private var isRecording: Bool {
        model.meetings?.isRecording ?? false
    }

    private var toggleDetail: String {
        if isRecording { return "Arrêtez l’enregistrement en cours pour éteindre la prise de notes." }
        return model.notetakerEnabled
            ? "Au début d’un appel, Souffle propose de prendre des notes\u{00A0}; rien ne démarre sans votre clic. Vos réunions restent si vous éteignez."
            : "Souffle propose de prendre des notes au début d’un appel (Meet, Zoom, Teams, Slack), puis écrit un compte rendu."
    }

    /// Le son du Mac, c'est-à-dire les autres participants. Son état vient des enregistrements (`SystemAudioAccess`).
    private var systemAudioCard: some View {
        let access = model.systemAudioAccess
        return PermissionCard(symbol: "speaker.wave.2", title: Self.title(access), detail: Self.detail(access),
                              granted: access == .works) {
            if access == .looksBlocked {
                Button("Ouvrir Réglages Système", action: Permissions.openSystemAudioSettings)
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private static func title(_ access: SystemAudioAccess) -> String {
        switch access {
        case .notAsked: "Son du Mac"
        case .works: "Son du Mac autorisé"
        case .looksBlocked: "Son du Mac bloqué\u{00A0}?"
        }
    }

    private static func detail(_ access: SystemAudioAccess) -> String {
        switch access {
        case .notAsked: "Pour entendre les autres participants. macOS vous le demandera au premier enregistrement."
        case .works: "Les autres participants sont bien enregistrés."
        case .looksBlocked: "Le dernier enregistrement n’a capté que du silence pendant qu’un son jouait. Autorisez Souffle dans Confidentialité et sécurité."
        }
    }

    static func label(_ retention: RetentionPolicy) -> String {
        switch retention.days {
        case nil: "Jusqu’à leur suppression"
        case 365: "1 an"
        case let days?: "\(days) jours"
        }
    }
}
