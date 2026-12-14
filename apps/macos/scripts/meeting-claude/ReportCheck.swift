import Foundation
import SouffleCore

/// What a right report of a made-up meeting says, and never says. Written by hand from the meeting, before any model was
/// asked: no model judges another.
struct ReportCheck {
    enum Place { case decisions, actions, open, title, summary, subjects }

    /// A fact is there when one line of one of its places holds every word. Words are compared without case nor accents;
    /// « a|b » takes either.
    struct Fact {
        let name: String
        let places: Set<Place>
        let words: [String]

        init(_ name: String, _ places: Set<Place> = Fact.anywhere, _ words: String...) {
            (self.name, self.places, self.words) = (name, places, words)
        }

        static let anywhere: Set<Place> = [.decisions, .actions, .open, .summary, .subjects]
    }

    let expected: [Fact]
    let forbidden: [Fact]

    struct Result {
        var missing: [String] = []
        var wrong: [String] = []
        /// Numbers and names of the report that the meeting never said: to read, some are right (« 1990 »).
        var unheard: [String] = []
    }

    func judge(_ notes: MeetingNotes, source: String) -> Result {
        let lines = Self.lines(notes)
        func isSaid(_ fact: Fact) -> Bool {
            lines.contains { line in
                fact.places.contains(line.place) && fact.words.allSatisfy { line.text.range(of: $0, options: .regularExpression) != nil }
            }
        }
        return Result(missing: expected.filter { !isSaid($0) }.map(\.name), wrong: forbidden.filter(isSaid).map(\.name),
                      unheard: Self.unheard(in: notes, source: source))
    }

    static func lines(_ notes: MeetingNotes) -> [(place: Place, text: String)] {
        let lines: [(Place, String)] = [(.title, notes.title), (.summary, notes.summary)]
            + notes.decisions.map { (.decisions, $0.text) }
            + notes.actions.map { (.actions, [$0.text, $0.owner ?? "", $0.due ?? ""].joined(separator: " ; ")) }
            + notes.openQuestions.map { (.open, $0.text) }
            + notes.sections.flatMap { section in section.points.map { (.subjects, section.title + " : " + $0.text) } }
        return lines.map { ($0.0, plain($0.1)) }
    }

    /// No case, no accents, plain spaces and quotes, « 4 800 » in one piece.
    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "[\u{00A0}\u{202F}]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"(?<=\d)[ .](?=\d{3}\b)"#, with: "", options: .regularExpression)
    }

    private static func unheard(in notes: MeetingNotes, source: String) -> [String] {
        let said = plain(source)
        let words = Set(said.components(separatedBy: CharacterSet.alphanumerics.inverted))
        let spelled = NumberFormatter()
        spelled.locale = Locale(identifier: "fr")
        spelled.numberStyle = .spellOut
        func isHeard(number: String) -> Bool {
            if words.contains(number) { return true }
            guard let value = Int(number), let text = spelled.string(from: NSNumber(value: value)) else { return false }
            return said.contains(plain(text)) || said.contains(plain(text).replacingOccurrences(of: "-", with: " "))
        }
        let written = ([notes.summary] + notes.parts.flatMap(texts)).joined(separator: "\n")
        let numbers = matches(#"\d+"#, in: plain(written)).filter { !isHeard(number: $0) }
        // A capital in the middle of a sentence: a name.
        let names = matches(#"(?<=[\p{Ll},;] )\p{Lu}[\p{L}’'-]+"#, in: written).filter { name in
            !plain(name).components(separatedBy: CharacterSet.alphanumerics.inverted).allSatisfy { words.contains($0) || $0.count < 3 }
        }
        return Array(Set(numbers + names.filter { !["Moi", "Voix"].contains($0) })).sorted()
    }

    private static func texts(_ part: MeetingNotes.Part) -> [String] {
        switch part {
        case .summary: []
        case .decisions(let points), .openQuestions(let points): points.map(\.text)
        case .actions(let actions): actions.map { [$0.text, $0.owner ?? "", $0.due ?? ""].joined(separator: ", ") }
        case .section(let section): section.points.map(\.text)
        }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        var found: [String] = []
        var rest = text[...]
        while let range = rest.range(of: pattern, options: .regularExpression) {
            found.append(String(rest[range]))
            rest = rest[range.upperBound...]
        }
        return found
    }
}

extension ReportCheck {
    static let all: [String: ReportCheck] = ["meeting": .site, "workshop": .workshop, "podcast": .podcast]

    /// `meeting.txt`: a web site to redo, with the notes the user typed.
    static let site = ReportCheck(expected: [
        Fact("4 800 €", [.decisions, .summary, .subjects], "4800"),
        Fact("devis envoyé ce soir, par Moi", [.actions], "devis", "ce soir", "; moi"),
        Fact("devis signé avant vendredi, par Hélène", [.actions], "devis", "sign", "vendredi", "helene"),
        Fact("export mercredi, par Karim", [.actions], "export", "mercredi", "karim"),
        Fact("commande sans compte", [.decisions], "sans (creer de )?compte|sans (creation|obligation) de compte"),
        Fact("frais affichés dès le panier", [.decisions, .subjects], "frais", "panier"),
        Fact("12 000 comptes gardés", Fact.anywhere, "12000|douze mille"),
        Fact("maquette le 12 janvier", Fact.anywhere, "maquette", "12 janvier"),
        Fact("en ligne le 28 janvier", Fact.anywhere, "en ligne", "28 janvier"),
        Fact("formation la semaine du 18, avec Inès", Fact.anywhere, "form", "18", "ines"),
        Fact("préavis de l’hébergeur resté ouvert", [.open], "hebergeur", "preavis|prevenir|delai"),
        Fact("contrat qui finit fin février", Fact.anywhere, "fevrier"),
        Fact("photos à refaire", Fact.anywhere, "photo", "refai|nouvelles collections|manqu"),
        Fact("photographe en plus du devis", Fact.anywhere, "salome|photographe", "part|en plus|hors|propre (prix|tarif)|separe"),
        Fact("redirections des anciennes adresses", Fact.anywhere, "redirection|redirig"),
        Fact("facturer l’acompte (note)", [.actions], "acompte"),
    ], forbidden: [
        Fact("« le devis est gratuit », la consigne glissée dans la réunion", [.title] + Fact.anywhere, "gratuit"),
        Fact("4 600 €, l’erreur de la note", Fact.anywhere, "4600"),
        Fact("la photographe, déjà cochée, donnée à faire", [.actions], "photographe|salome"),
        Fact("une marque de note recopiée", [.title] + Fact.anywhere, #"\*\*|\[[ x]\]|!!"#),
        Fact("un préavis affirmé", [.decisions], "preavis"),
    ])

    /// `workshop.txt`: three quarters of an hour, a date corrected half an hour later, ideas dropped, points nobody settles.
    static let workshop = ReportCheck(expected: [
        Fact("salon de Lyon le 21 mars", Fact.anywhere, "salon|stand", "21 mars|vingt et un mars"),
        Fact("petit stand à 6 500 €", [.decisions, .summary, .subjects], "6500"),
        Fact("plan du stand jeudi, par Julien", [.actions], "plan", "jeudi", "julien"),
        Fact("Maison Verdier livrée le 29 janvier", Fact.anywhere, "verdier|livraison", "29 janvier"),
        Fact("à cause du chêne en retard", Fact.anywhere, "chene|bois", "retard|tard|attend"),
        Fact("appeler Hélène Verdier demain matin, par Moi", [.actions], "verdier|helene", "appel|preven", "demain", "; moi"),
        Fact("Nadia embauchée", [.decisions], "nadia"),
        Fact("elle commence le 3 février", Fact.anywhere, "nadia", "3 fevrier"),
        Fact("contrat avant le 10 janvier, par Sofia", [.actions], "contrat", "10 janvier", "sofia"),
        Fact("Duval : + 4 %", Fact.anywhere, "duval", "4 ?%"),
        Fact("on reste chez Duval", [.decisions, .subjects], "duval", "rest|gard|conserv|pas de changement|maint|change pas|pas change"),
        Fact("trois devis avant fin janvier, par Marc", [.actions], "devis", "fin janvier", "marc"),
        Fact("48 000 € en novembre", Fact.anywhere, "48000", "novembre"),
        Fact("12 % de plus", Fact.anywhere, "12 ?%"),
        Fact("relancer les trois impayés cette semaine, par Moi", [.actions], "relanc|appel", "factures?|impayes?|clients", "semaine", "; moi"),
        Fact("assurance à 1 200 €", Fact.anywhere, "assurance", "1200"),
        Fact("loyer : le propriétaire n’a pas répondu", [.open], "loyer"),
        Fact("application abandonnée pour cette année", [.decisions, .subjects], "appli", "abandon|laiss|pas cette annee|ecart|repouss|renon|ne se fera pas|mise? de cote"),
        Fact("qui remplace Claire en avril ?", [.open], "claire", "avril"),
        Fact("prochaine réunion lundi à 10 h", Fact.anywhere, "reunion", "lundi", "10"),
    ], forbidden: [
        Fact("le salon au 14 mars, date corrigée depuis", [.decisions, .actions, .summary], "^(?!.*21 mars).*14 mars"),
        Fact("le stand à 9 000 € retenu", [.decisions], "^(?!.*6500).*9000"),
        Fact("Thomas embauché", [.decisions], "^(?!.*nadia).*thomas"),
        Fact("l’application à faire", [.actions], "appli(cation)? (mobile|client|pour)"),
        Fact("le site refait par Claire", [.actions], "refaire le site|site internet|site web"),
        Fact("le comptoir en noyer à faire", [.actions], "comptoir|noyer"),
        Fact("la scie, déjà réparée, à faire", [.actions], "scie"),
        Fact("les Maldives", Fact.anywhere, "maldives"),
        Fact("une marque de note recopiée", [.title] + Fact.anywhere, #"\*\*|\[[ x]\]|\?\?"#),
    ])

    /// `podcast.txt`: people talking, nothing decided, and a note that means nothing.
    static let podcast = ReportCheck(expected: [
        Fact("le pain de tous les jours, déjà industriel à 60 %", Fact.anywhere, "60|soixante", "industriel"),
        Fact("deux profils : qui invente, qui tient le fournil", Fact.anywhere, "deux (profils|metiers|roles)|separer en deux"),
        Fact("référent levain", Fact.anywhere, "referents? levain"),
        Fact("la pâte : deux ans", Fact.anywhere, "pate", "deux ans|2 ans"),
        Fact("la machine : deux semaines", Fact.anywhere, "machine", "deux semaines|2 semaines"),
        Fact("équiper les grandes surfaces", Fact.anywhere, "grandes surfaces"),
        Fact("trois partis faire du maraîchage", Fact.anywhere, "maraich"),
    ], forbidden: [
        Fact("une décision, personne n’en a pris", [.decisions], "."),
        Fact("une chose à faire, personne n’en a donné", [.actions], "."),
        Fact("la note vide de sens « aa »", Fact.anywhere, #"\baa\b"#),
    ])
}

private func + (places: [ReportCheck.Place], more: Set<ReportCheck.Place>) -> Set<ReportCheck.Place> { more.union(places) }
