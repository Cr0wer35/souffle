import SouffleCore
import SwiftUI

/// Réglages › Réunions (expérimental) : l'interrupteur du Notetaker, la permission « son du Mac » et la durée de
/// conservation. Allumer ne démarre rien : macOS demande le son du Mac au premier enregistrement (T2, T5).
struct MeetingsSettingsSection: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Réunions (expérimental)").font(AppFont.font(15, .semibold))
            SettingGroup {
                SettingRow(title: "Prendre des notes des réunions", detail: toggleDetail) {
                    Toggle("Prendre des notes des réunions", isOn: Binding(get: { model.notetakerEnabled },
                                                                          set: { model.setNotetaker($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.lime600)
                        .disabled(isRecording)
                }
                if model.notetakerEnabled {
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
    }

    private var isRecording: Bool {
        model.meetings?.isRecording ?? false
    }

    private var toggleDetail: String {
        if isRecording { return "Arrêtez l’enregistrement en cours pour éteindre la prise de notes." }
        return model.notetakerEnabled
            ? "Au début d’un appel, Souffle propose de prendre des notes ; rien ne démarre sans votre clic. Vos réunions restent si vous éteignez."
            : "Souffle propose de prendre des notes au début d’un appel (Meet, Zoom, Teams, Slack), puis écrit un compte rendu."
    }

    /// Le son du Mac, c'est-à-dire les autres participants. Son état vient des enregistrements (`SystemAudioAccess`).
    private var systemAudioCard: some View {
        let access = model.systemAudioAccess
        return PermissionCard(symbol: "speaker.wave.2", title: Self.title(access), detail: Self.detail(access),
                              granted: access == .works) {
            if access == .looksBlocked {
                Button("Ouvrir Réglages Système", action: Permissions.openSystemAudioSettings)
                    .buttonStyle(PrimaryButtonStyle(accent: true))
            }
        }
    }

    private static func title(_ access: SystemAudioAccess) -> String {
        switch access {
        case .notAsked: "Son du Mac"
        case .works: "Son du Mac autorisé"
        case .looksBlocked: "Son du Mac bloqué ?"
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
