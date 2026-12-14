import Foundation
import Testing
@testable import SouffleCore

@Suite("MeetingMarkdown")
struct MeetingMarkdownTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!
    // 11 décembre 2026, 14:30 à Paris.
    private let start = Date(timeIntervalSince1970: 1_796_995_800)

    /// Le titre est celui de la fiche : renommé par l'utilisateur, il passe avant celui du compte rendu.
    @Test func rendersNotesWithFrenchTypography() {
        let record = MeetingRecord(
            startedAt: start, platform: .meet, title: "Appel Lumen", status: .notesReady,
            segments: [
                TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 2_000, text: "On valide ?"),
                TranscriptSegment(source: .microphone, startMs: 64_000, endMs: 66_000, text: "Oui."),
                TranscriptSegment(source: .microphone, startMs: 67_000, endMs: 68_000, text: "J'envoie le devis."),
            ],
            notes: MeetingNotes(title: "Devis validé", summary: "Le devis est validé.", decisions: ["Valider le devis"],
                                actions: [ActionItem(text: "Envoyer le devis", owner: "Moi", due: "vendredi"), ActionItem(text: "Archiver")])
        )
        let expected = """
        # Appel Lumen

        11 décembre 2026 à 14:30

        ## Résumé

        Le devis est validé.

        ## Décisions

        - Valider le devis

        ## Actions

        - Envoyer le devis (Moi, échéance\u{00A0}: vendredi)
        - Archiver

        """
        #expect(MeetingMarkdown.render(record, part: .report, timeZone: paris) == expected)
        #expect(MeetingMarkdown.render(record, part: .transcript, timeZone: paris) == """
        # Appel Lumen

        11 décembre 2026 à 14:30

        ## Transcription

        [00:00] Voix 2\u{00A0}: On valide ?
        [01:04] Moi\u{00A0}: Oui. J'envoie le devis.

        """)
    }

    @Test func withoutNotesKeepsTheRecordTitleAndSkipsEmptySections() {
        let record = MeetingRecord(startedAt: start, title: "Réunion", status: .interrupted)
        #expect(MeetingMarkdown.render(record, part: .report, timeZone: paris) == "# Réunion\n\n11 décembre 2026 à 14:30\n")
    }
}

/// « Copier » copie ce qu'on lit : l'onglet ouvert, pas toute la réunion.
@Suite("Copying a part of a meeting")
struct MeetingPartTests {
    private let record = MeetingRecord(
        startedAt: Date(timeIntervalSince1970: 1_796_995_800), title: "Point",
        segments: [TranscriptSegment(source: .microphone, startMs: 0, endMs: 1_000, text: "Bonjour.")],
        notes: MeetingNotes(title: "", summary: "Rien."), userNotes: "devis 4800")

    @Test func eachPartHoldsItsOwnTextOnly() {
        let report = MeetingMarkdown.render(record, part: .report)
        #expect(report.contains("Rien.") && !report.contains("Bonjour.") && !report.contains("devis"))
        let transcript = MeetingMarkdown.render(record, part: .transcript)
        #expect(transcript.contains("Bonjour.") && !transcript.contains("Rien."))
        #expect(MeetingMarkdown.render(record, part: .userNotes) == "devis 4800")
    }
}

@Suite("Meeting voices and clock")
struct MeetingVoicesTests {
    @Test func aNamedVoiceShowsItsNameEverywhereElseKeepsItsNumber() {
        let named = SpeakerTurn(source: .system, speakerIndex: 0, startMs: 0, endMs: 1, text: "Bonjour")
        let other = SpeakerTurn(source: .system, speakerIndex: 1, startMs: 0, endMs: 1, text: "Salut")
        let me = SpeakerTurn(source: .microphone, speakerIndex: nil, startMs: 0, endMs: 1, text: "Oui")
        let names = [0: "Claire"]
        #expect([named, other, me].map { $0.label(names: names) } == ["Claire", "Voix 3", "Moi"])
        // Le micro n'a pas de numéro de voix : un nom pour la voix 0 ne s'y applique jamais.
        #expect(SpeakerTurn(source: .microphone, speakerIndex: 0, startMs: 0, endMs: 1, text: "").label(names: names) == "Moi")
    }

    @Test func markdownAndPromptUseTheNames() {
        let record = MeetingRecord(startedAt: Date(timeIntervalSince1970: 0), title: "Point",
                                   segments: [TranscriptSegment(source: .system, speakerIndex: 0, startMs: 4_000, endMs: 5_000, text: "On valide.")],
                                   speakerNames: [0: "Claire"])
        #expect(MeetingMarkdown.render(record, part: .transcript).contains("[00:04] Claire\u{00A0}: On valide."))
        let request = MeetingNotesPrompt.make(turns: SpeakerTurn.turns(from: record.segments), names: record.speakerNames,
                                              platform: nil, startedAt: record.startedAt, languageCode: "fr")
        #expect(request.user.contains("[00:04] Claire: On valide."))
    }

    @Test func clockLabelsReadBack() {
        for ms in [0, 4_000, 724_000, 3_729_000] {
            #expect(MeetingClock.milliseconds(fromLabel: MeetingClock.label(ms)) == ms)
        }
        #expect(MeetingClock.milliseconds(fromLabel: " 12:04 ") == 724_000)
        for bad in ["", "12", "12:", "12:60", "-1:00", "a:bc", "1:2:3:4", "١٢:٠٤"] {
            #expect(MeetingClock.milliseconds(fromLabel: bad) == nil, "\(bad)")
        }
    }
}
