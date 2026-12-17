import Foundation
import Observation
import SouffleCore

/// La réunion en cours, telle que la petite fenêtre la montre : les notes de l'utilisateur et ce qui se dit. Elle
/// appartient à sa réunion : une autre qui commence a la sienne, jamais les notes de celle-ci.
@MainActor
@Observable
final class LiveCall {
    let id: UUID
    /// Les notes de l'utilisateur, au fil de la frappe ; `ActiveMeeting` les écrit.
    var notes = ""
    /// Le disque a refusé la dernière écriture des notes ; elle est refaite toutes les quelques secondes.
    var notesRefused = false
    private(set) var partials = LivePartials()
    /// Change quand du texte s'ajoute à la transcription.
    private var revision = 0
    @ObservationIgnored private var cached: (revision: Int, turns: [SpeakerTurn])?
    @ObservationIgnored private let segments: () -> [TranscriptSegment]

    init(id: UUID, segments: @escaping () -> [TranscriptSegment]) {
        self.id = id
        self.segments = segments
    }

    /// Ce qui est écrit jusqu'ici, sans l'écho des haut-parleurs. Calculé seulement si quelqu'un le lit.
    var turns: [SpeakerTurn] {
        if let cached, cached.revision == revision { return cached.turns }
        let turns = SpeakerTurn.withoutEcho(segments())
        cached = (revision, turns)
        return turns
    }

    func heard(_ output: TranscriberOutput, from source: TranscriptSource, wrote: Bool) {
        var changed = partials
        changed.apply(output, from: source, wrote: wrote)
        if changed != partials { partials = changed }
        if wrote { transcriptGrew() }
    }

    /// Des mots d'avant une pause arrivent après elle : ils s'ajoutent, sans rien dire de ce qui se dit maintenant.
    func transcriptGrew() {
        revision += 1
    }

    /// Une pause, la fin, une capture relancée : plus personne ne parle.
    func silence() {
        partials.clear()
    }
}
