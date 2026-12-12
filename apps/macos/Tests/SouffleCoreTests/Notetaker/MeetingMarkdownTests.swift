import Foundation
import Testing
@testable import SouffleCore

@Suite("MeetingMarkdown")
struct MeetingMarkdownTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!
    // 11 décembre 2026, 14:30 à Paris.
    private let start = Date(timeIntervalSince1970: 1_796_995_800)

    @Test func rendersNotesThenTranscriptWithFrenchTypography() {
        let record = MeetingRecord(
            startedAt: start, platform: .meet, title: "Réunion Google Meet", status: .notesReady,
            segments: [
                TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 2_000, text: "On valide ?"),
                TranscriptSegment(source: .microphone, startMs: 64_000, endMs: 66_000, text: "Oui."),
                TranscriptSegment(source: .microphone, startMs: 67_000, endMs: 68_000, text: "J'envoie le devis."),
            ],
            notes: MeetingNotes(title: "Devis validé", summary: "Le devis est validé.", decisions: ["Valider le devis"],
                                actions: [ActionItem(text: "Envoyer le devis", owner: "Moi", due: "vendredi"), ActionItem(text: "Archiver")])
        )
        let expected = """
        # Devis validé

        11 décembre 2026 à 14:30

        ## Résumé

        Le devis est validé.

        ## Décisions

        - Valider le devis

        ## Actions

        - Envoyer le devis (Moi, échéance\u{00A0}: vendredi)
        - Archiver

        ## Transcription

        [00:00] Intervenant 1\u{00A0}: On valide ?
        [01:04] Moi\u{00A0}: Oui. J'envoie le devis.

        """
        #expect(MeetingMarkdown.render(record, timeZone: paris) == expected)
    }

    @Test func withoutNotesKeepsTheRecordTitleAndSkipsEmptySections() {
        let record = MeetingRecord(startedAt: start, title: "Réunion", status: .interrupted)
        #expect(MeetingMarkdown.render(record, timeZone: paris) == "# Réunion\n\n11 décembre 2026 à 14:30\n")
    }
}
