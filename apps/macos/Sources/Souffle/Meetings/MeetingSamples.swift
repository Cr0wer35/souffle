import Foundation
import SouffleCore

/// Réunions d'exemple, datées par rapport à maintenant, pour le rendu des écrans en image.
enum MeetingSamples {
    static func records(now: Date = Date(), calendar: Calendar = .current) -> [MeetingRecord] {
        let today = calendar.startOfDay(for: now)
        func at(_ daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(byAdding: DateComponents(day: -daysAgo, hour: hour, minute: minute), to: today) ?? now
        }
        let recordingStart = now.addingTimeInterval(-18 * 60)
        return [
            MeetingRecord(startedAt: recordingStart, platform: .zoom, title: "Appel client Lumen", status: .recording,
                          segments: [
                              segment(.microphone, nil, 2, "Bonjour à tous, merci d’être là."),
                              segment(.system, 0, 9, "Bonjour\u{00A0}! On commence par le planning\u{00A0}?"),
                          ]),
            productReview(startedAt: at(0, 10, 2)),
            MeetingRecord(startedAt: at(1, 16, 0), endedAt: at(1, 16, 35), platform: .teams,
                          title: "Entretien designer produit", status: .transcribed,
                          segments: [
                              segment(.system, 0, 5, "Pouvez-vous nous présenter votre dernier projet\u{00A0}?"),
                              segment(.microphone, nil, 14, "Oui, une app de prise de rendez-vous pour des kinés."),
                          ]),
            MeetingRecord(startedAt: at(1, 9, 30), endedAt: at(1, 9, 41), platform: .slackHuddle,
                          title: "Synchro technique", status: .interrupted,
                          segments: [
                              segment(.microphone, nil, 3, "On regarde la migration de la base\u{00A0}?"),
                              segment(.system, 0, 11, "Oui, la v3 est prête, il reste les tests."),
                          ],
                          gaps: [TranscriptGap(source: .system, startMs: 240_000, endMs: 282_000)]),
            MeetingRecord(startedAt: at(3, 11, 0), endedAt: at(3, 11, 28), platform: .meet,
                          title: "Revue du budget du premier trimestre", status: .notesReady,
                          segments: [
                              segment(.system, 0, 4, "Le poste marketing dépasse de 8\u{00A0}%."),
                              segment(.microphone, nil, 12, "On le compense sur les salons."),
                          ],
                          notes: MeetingNotes(title: "Budget T1", summary: "Le marketing dépasse de 8\u{00A0}%\u{202F}; l’écart est compensé en renonçant à un salon.",
                                              decisions: ["Renoncer au salon de mars."],
                                              actions: [ActionItem(text: "Prévenir l’organisateur du salon", owner: "Claire", due: "lundi")])),
        ]
    }

    /// La réunion la plus complète : compte rendu, trois voix, une pause.
    static func productReview(startedAt: Date) -> MeetingRecord {
        MeetingRecord(
            startedAt: startedAt, endedAt: startedAt.addingTimeInterval(42 * 60), platform: .meet,
            title: "Point produit de la semaine", status: .notesReady,
            segments: [
                segment(.microphone, nil, 4, "Bonjour à tous. On fait le point sur le lancement de la version 2."),
                segment(.system, 0, 12, "Côté design, les écrans sont prêts. Il reste la page des réglages."),
                segment(.system, 1, 31, "Pour moi, le vrai risque, c’est la date. Le 15 janvier me paraît serré."),
                segment(.microphone, nil, 48, "D’accord. Qu’est-ce qui bloque, concrètement\u{00A0}?"),
                segment(.system, 1, 61, "Les tests sur les vieux Mac. Il nous faut une semaine de plus."),
                segment(.system, 0, 80, "Je peux finir les réglages d’ici vendredi."),
                segment(.microphone, nil, 95, "Alors on décale au 22 janvier, et on garde la bêta privée pour le 8."),
                segment(.system, 1, 300, "C’est bon pour moi. J’écris aux bêta-testeurs demain."),
                segment(.microphone, nil, 318, "Parfait. Claire, tu prépares l’annonce\u{00A0}?"),
                segment(.system, 0, 326, "Oui, je l’envoie pour relecture jeudi."),
            ],
            gaps: [
                TranscriptGap(source: .microphone, startMs: 120_000, endMs: 240_000, kind: .pause),
                TranscriptGap(source: .system, startMs: 120_000, endMs: 240_000, kind: .pause),
            ],
            notes: MeetingNotes(
                title: "Lancement de la version 2",
                summary: "Les écrans sont prêts, sauf les réglages. Les tests sur les anciens Mac demandent une semaine de plus\u{00A0}: le lancement passe du 15 au 22 janvier, la bêta privée reste au 8.",
                decisions: [NotePoint(text: "Lancement décalé au 22 janvier, une semaine de tests en plus.", atMs: 95_000,
                                      fromNote: "Lancement décalé au 22 janvier"),
                            NotePoint(text: "Bêta privée maintenue au 8 janvier.", atMs: 95_000)],
                actions: [
                    ActionItem(text: "Finir la page des réglages", owner: "Claire", due: "vendredi", atMs: 80_000, done: true),
                    ActionItem(text: "Écrire aux bêta-testeurs", owner: "Voix 3", due: "demain", atMs: 300_000),
                    ActionItem(text: "Préparer l’annonce du lancement", owner: "Claire", due: "jeudi", atMs: 318_000,
                               fromNote: "Préparer l’annonce"),
                ],
                openQuestions: [NotePoint(text: "Faut-il prévenir les clients actuels avant la bêta\u{00A0}?", atMs: 61_000,
                                          fromNote: "prévenir les clients actuels")],
                suggestions: ["Pourquoi décaler au 22\u{00A0}?", "Qu’est-ce qui bloque les tests\u{00A0}?"],
                sections: subjects),
            speakerNames: [0: "Claire"],
            userNotes: "**Lancement 22 janv**\n- [ ] claire -> annonce jeudi\n- [x] page des réglages\n- prévenir clients actuels\u{00A0}?")
    }

    private static let subjects = [
        NoteSection(title: "La date du lancement", points: [
            NotePoint(text: "Le 15 janvier paraissait trop serré\u{00A0}: les tests sur les vieux Mac demandent une semaine de plus.", atMs: 31_000),
            NotePoint(text: "La bêta privée, elle, peut partir le 8 sans attendre ces tests.", atMs: 95_000),
        ]),
        NoteSection(title: "L’état des écrans", points: [
            NotePoint(text: "Tous les écrans sont dessinés, sauf la page des réglages.", atMs: 12_000),
            NotePoint(text: "L’annonce sera relue jeudi, avant d’être envoyée aux bêta-testeurs.", atMs: 326_000),
        ]),
    ]

    /// Un podcast écouté : rien n'est décidé, tout est dans les sujets.
    static let podcastNotes = MeetingNotes(
        title: "L’avenir du métier de boulanger",
        summary: "Une discussion sur la survie du métier de boulanger face aux fournils centraux et aux machines. À retenir\u{00A0}: le pain artisanal garde sa place, à condition de maîtriser d’abord la pâte.",
        openQuestions: [NotePoint(text: "Le référent levain dans chaque boutique est-il un vrai métier ou une mode\u{00A0}?", atMs: 72_000)],
        sections: [
            NoteSection(title: "Pain industriel et pain artisanal", points: [
                NotePoint(text: "Le pain de tous les jours serait déjà industriel à 60\u{00A0}%, tandis que le pain qu’on va chercher exprès n’a jamais aussi bien marché.", atMs: 31_000),
                NotePoint(text: "Certains quartiers n’ont plus un seul artisan, alors que trente personnes font la queue devant ceux qui restent.", atMs: 3_000),
            ]),
            NoteSection(title: "La place de la machine", points: [
                NotePoint(text: "Trois boulangers sont partis faire du maraîchage, par peur que la machine prenne leur place.", atMs: 214_000),
                NotePoint(text: "Pour Bastien, le boulanger garde les mains dans la pâte et la machine se charge du pétrissage de nuit.", atMs: 224_000),
            ]),
            NoteSection(title: "Conseils pour débuter", points: [
                NotePoint(text: "La pâte demande deux ans, la machine s’apprend en deux semaines.", atMs: 268_000),
                NotePoint(text: "Au recrutement, les mains comptent plus que le diplôme.", atMs: 268_000),
            ]),
        ])

    static let missed = """
        Les trois dernières minutes\u{00A0}:
        - Le devis à 4\u{00A0}800\u{00A0}€ est accepté.
        - Le site doit être en ligne avant fin janvier.
        - Personne n’a encore pris la relance de l’hébergeur.
        """

    static let recap = """
        Le lancement passe au 22 janvier, pour laisser une semaine de tests en plus.

        # Décidé
        - Lancement le 22, bêta privée le 8
        - Les réglages restent dans la version 2

        # À faire
        - Claire\u{00A0}: page des réglages, vendredi
        - Claire\u{00A0}: annonce du lancement, jeudi
        - Voix 3\u{00A0}: prévenir les bêta-testeurs, demain

        # En suspens
        - Prévenir les clients actuels avant la bêta\u{00A0}?
        """

    static let mail = """
        Objet\u{00A0}: Lancement de la version 2, ce qui est décidé

        Bonjour à tous,

        Merci pour ce point. Le lancement passe au 22 janvier, pour une semaine de tests en plus. La bêta privée reste au 8.

        - Claire finit la page des réglages vendredi et prépare l’annonce pour jeudi.
        - Les bêta-testeurs sont prévenus demain.

        Il reste à décider si nous prévenons les clients actuels avant la bêta.

        Bonne journée,
        """

    /// Un appel en cours, avec des notes et une phrase qu'on est en train de dire.
    @MainActor
    static func call() -> LiveCall {
        let call = LiveCall(id: UUID()) {
            [
                segment(.microphone, nil, 588, "Alors, pour le site, vous avez reçu notre proposition\u{00A0}?"),
                segment(.system, 1, 601, "Oui, on l’a relue hier avec toute l’équipe. Dans l’ensemble ça nous va très bien, la page d’accueil avec la vidéo de l’atelier, on la garde, on l’adore. Par contre le panier actuel perd des clients. On a regardé, un client sur trois abandonne au moment de choisir la livraison."),
                segment(.system, 1, 634, "Les frais apparaissent à la fin, et il faut créer un compte pour commander. C’est trop long, surtout sur téléphone, et on le sait depuis un moment."),
                segment(.system, 2, 652, "Attention, il faudra garder les comptes existants, on en a à peu près douze mille."),
                segment(.microphone, nil, 660, "On les reprend tous. Il nous faudra juste un export de la base, et on affiche les frais dès le panier."),
                segment(.system, 2, 671, "Je vous prépare l’export, mais pas avant mercredi, je suis en inventaire."),
                segment(.system, 1, 684, "Et pour le prix, on était sur quatre mille huit cents euros, c’est ça\u{00A0}? Pour nous c’est bon."),
            ]
        }
        call.notes = "**Devis 4 800 €**, à signer\n- mise en ligne *avant fin janvier*\n  - frais affichés dès le panier\n- 12 000 comptes à reprendre\n- [x] relire la proposition\n- [ ] demander l’export à Karim\n- [ ] qui relance l’hébergeur\u{00A0}?"
        call.heard(.event(.partial(text: "Il reste la question de l’hébergeur…"), sessionOffsetMs: 0, receivedAtMs: 0), from: .system, wrote: false)
        return call
    }

    /// Une phrase, `second` secondes après le début ; environ 3 mots par seconde.
    private static func segment(_ source: TranscriptSource, _ speaker: Int?, _ second: Int, _ text: String) -> TranscriptSegment {
        let words = text.split(separator: " ").count
        return TranscriptSegment(source: source, speakerIndex: speaker, startMs: second * 1000,
                                 endMs: second * 1000 + words * 330, text: text)
    }
}
