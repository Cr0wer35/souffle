import SouffleCore

/// Le compte rendu d'exemple des Réglages : la même réunion dans chaque style, sans appel à Claude. « À ma façon » suit
/// les idées proposées ; le reste des consignes se voit à la réunion suivante.
enum ReportExample {
    static let instructions = "Commence par les décisions. Ajoute une partie Risques. Pas de résumé."

    /// Une consigne toute prête, ajoutée d'un clic.
    struct Idea {
        let label: String
        let sentence: String
    }

    static let risks = Idea(label: "Partie Risques", sentence: "Ajoute une partie Risques.")
    static let decisionsFirst = Idea(label: "Décisions en premier", sentence: "Commence par les décisions.")
    static let noSummary = Idea(label: "Sans résumé", sentence: "Pas de résumé.")
    static let names = Idea(label: "Qui a dit quoi", sentence: "Dis qui a proposé chaque décision.")
    static let ideas = [risks, decisionsFirst, noSummary, names]

    static func notes(_ recipe: ReportRecipe) -> MeetingNotes {
        switch recipe.style {
        case .standard: standard
        case .short: MeetingNotes(
            title: "", summary: "",
            decisions: [NotePoint(text: "Lancement le 22 janvier, bêta privée le 8.", atMs: 95_000, fromNote: "Lancement le 22 janvier")],
            actions: [ActionItem(text: "Préparer l’annonce", owner: "Claire", due: "jeudi", atMs: 318_000)],
            openQuestions: [NotePoint(text: "À trancher\u{00A0}: prévenir les clients actuels avant la bêta\u{00A0}?", atMs: 61_000)],
            recipe: recipe)
        case .detailed: detailed(recipe)
        case .custom: custom(recipe)
        }
    }

    private static let standard = MeetingNotes(
        title: "",
        summary: "Les écrans sont prêts, sauf les réglages. Les tests sur les anciens Mac demandent une semaine de plus.",
        decisions: [NotePoint(text: "Lancement décalé au 22 janvier.", atMs: 95_000, fromNote: "Lancement décalé au 22 janvier"),
                    NotePoint(text: "Bêta privée maintenue au 8 janvier.", atMs: 95_000)],
        actions: [ActionItem(text: "Finir la page des réglages", owner: "Claire", due: "vendredi", atMs: 80_000, done: true),
                  ActionItem(text: "Préparer l’annonce", owner: "Claire", due: "jeudi", atMs: 318_000)],
        openQuestions: [NotePoint(text: "Prévenir les clients actuels avant la bêta\u{00A0}?", atMs: 61_000)],
        sections: [NoteSection(title: "La date du lancement", points: [
            NotePoint(text: "Le 15 janvier était trop serré pour tester sur les anciens Mac.", atMs: 31_000),
        ])])

    private static func detailed(_ recipe: ReportRecipe) -> MeetingNotes {
        var notes = standard
        notes.recipe = recipe
        notes.decisions = [NotePoint(text: "Lancement décalé au 22 janvier, pour tester sur les anciens Mac.", atMs: 95_000,
                                     fromNote: "Lancement décalé au 22 janvier"),
                           NotePoint(text: "Bêta privée maintenue au 8 janvier, sans attendre ces tests.", atMs: 95_000)]
        notes.sections = [
            NoteSection(title: "La date du lancement", points: [
                NotePoint(text: "Karim trouve le 15 janvier trop serré\u{00A0}: il reste à tester sur les anciens Mac.", atMs: 31_000),
                NotePoint(text: "Ces tests demandent une semaine de plus.", atMs: 61_000),
            ]),
            NoteSection(title: "L’état des écrans", points: [
                NotePoint(text: "Tous les écrans sont dessinés, sauf la page des réglages.", atMs: 12_000),
            ]),
        ]
        return notes
    }

    private static func custom(_ recipe: ReportRecipe) -> MeetingNotes {
        let asks = { (idea: Idea) in recipe.instructions.contains(idea.sentence) }
        var notes = standard
        notes.recipe = recipe
        if asks(names) {
            notes.decisions = [NotePoint(text: "Lancement décalé au 22 janvier, proposé par Karim.", atMs: 95_000,
                                         fromNote: "Lancement décalé au 22 janvier"),
                               NotePoint(text: "Bêta privée maintenue au 8 janvier, demandée par vous.", atMs: 95_000)]
        }
        if asks(risks) {
            notes.sections += [NoteSection(title: "Risques", points: [NotePoint(text: "Les anciens Mac ne sont pas encore testés.", atMs: 61_000)])]
        }
        if asks(noSummary) { notes.summary = "" }
        let usual = MeetingNotes.PartKey.allCases.map(\.rawValue)
        if asks(decisionsFirst) { notes.order = ["decisions", "Risques"] + usual } else { notes.order = ["summary", "decisions", "Risques"] }
        return notes
    }
}
