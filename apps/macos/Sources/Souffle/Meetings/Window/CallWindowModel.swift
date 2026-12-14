import Observation
import SouffleCore

/// Ce que la petite fenêtre d'un appel montre. L'état de l'enregistrement et ses boutons viennent de la languette
/// (`RecordingTabModel`), les notes et le texte de la réunion elle-même (`LiveCall`).
@MainActor
@Observable
final class CallWindowModel {
    enum Tab: Hashable {
        case notes
        case live
    }

    var tab = Tab.notes
    var call: LiveCall?
    /// Les questions posées sur cet appel ; elles restent quand la fenêtre se replie, et partent avec l'appel.
    var conversation: MeetingConversation?
    /// « En direct » suit la fin du texte, sauf si l'on est remonté lire.
    var followsEnd = true
    /// Première prise de parole montrée : elle ne bouge plus quand on est remonté lire.
    @ObservationIgnored private var firstShown = 0
    @ObservationIgnored var onFold: () -> Void = {}

    func shown(of count: Int, atMost longest: Int) -> Range<Int> {
        if followsEnd { firstShown = max(0, count - longest) }
        return min(firstShown, count)..<count
    }
}
