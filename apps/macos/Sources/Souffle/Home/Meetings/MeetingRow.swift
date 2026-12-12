import SouffleCore
import SwiftUI

/// Une réunion dans la liste : l'heure, le titre, le service, la durée et les voix, puis les actions et l'état.
/// Un clic ouvre le compte rendu.
struct MeetingRow: View {
    let record: MeetingRecord
    let hovered: Bool
    let writingNotes: Bool
    let onHover: (Bool) -> Void
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 20) {
                Text(MeetingLabels.time(record.startedAt))
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                    .frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 7) {
                    Text(record.title).font(AppFont.font(15, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    HStack(spacing: 8) {
                        if let platform = record.platform { MeetingChip(text: platform.displayName) }
                        Text("\(MeetingLabels.duration(of: record)) · \(MeetingLabels.voices(of: record))")
                            .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let actions = MeetingLabels.actions(of: record) {
                    MeetingChip(text: actions, icon: "checkmark")
                }
                let status = MeetingLabels.status(record.status, writingNotes: writingNotes)
                MeetingChip(text: status.text, style: status.style, icon: record.status == .recording ? "circle.fill" : nil)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hovered ? Theme.ink : Theme.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            .background(hovered ? Theme.surface : Color.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

/// Ligne grise pendant la lecture du stockage.
struct MeetingPlaceholderRow: View {
    var body: some View {
        HStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: 40, height: 12)
            VStack(alignment: .leading, spacing: 9) {
                RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: 220, height: 14)
                RoundedRectangle(cornerRadius: 4).fill(Theme.surface).frame(width: 140, height: 10)
            }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
    }
}
