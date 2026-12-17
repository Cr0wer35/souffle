"""Sections 02 to 14, 16 and 17 of the canvas: pictures, components and real screens of the Mac app and of the back office."""
import html

from boards import INK, SCREEN_EDGE, SECONDARY, SURFACE, Board, Pictures, animation, cell, document, picture, screen, sheet

DESK = "#DCE3EB"

# Where the clickable parts are on a 1000 x 660 window, in points.
SIDEBAR = {"Main.dc.html": (16, 99, 208, 40), "06-Historique.dc.html": (16, 141, 208, 40), "10-Liste.dc.html": (16, 183, 208, 40),
           "06-Progression.dc.html": (16, 225, 208, 40), "07-Mots.dc.html": (16, 267, 208, 40),
           "11-Dictee.dc.html": (16, 500, 208, 40), "13-Confidentialite.dc.html": (16, 542, 208, 40)}
SETTINGS = {"11-Dictee.dc.html": (287, 134, 98, 36), "11-Correction.dc.html": (387, 134, 126, 36), "11-Reunions.dc.html": (515, 134, 117, 36),
            "11-Compte.dc.html": (634, 134, 108, 36), "11-Avance.dc.html": (743, 134, 105, 36)}
PLUME = {"07-Mots.dc.html": (287, 134, 92, 36), "07-Raccourcis.dc.html": (381, 134, 134, 36), "07-Ton.dc.html": (517, 134, 76, 36)}
MEETING = {"10-Liste.dc.html": (280, 46, 90, 20), "10-Compte-rendu.dc.html": (287, 149, 133, 32), "10-Mes-notes.dc.html": (422, 149, 116, 32),
           "10-Questions.dc.html": (540, 149, 111, 32), "10-Transcription.dc.html": (653, 149, 130, 32)}


OFFICE = {"17-Aujourd-hui.dc.html": (16, 92, 200, 42), "17-Retours.dc.html": (16, 134, 200, 42), "17-Personnes.dc.html": (16, 176, 200, 42), "17-Performance.dc.html": (16, 218, 200, 42)}


class App:
    def __init__(self, pictures: Pictures):
        self.p = pictures

    def window(self, file: str, title: str, name: str, links: dict | None = None) -> Board:
        return screen(self.p, file, title, name, SIDEBAR | (links or {}), window=True)

    def plain(self, file: str, title: str, name: str) -> Board:
        return screen(self.p, file, title, name)

    def pieces(self, file, title, columns, items, size=(1000, 660)) -> Board:
        """`items`: (names, label, detail, background). A name is a picture, or a sprite played in place."""
        cells, used = [], []
        for names, label, detail, background in items:
            names = names if isinstance(names, list) else [names]
            used += names
            content = "".join(animation(self.p, n) if n in self.p.sprites else picture(self.p, n) for n in names)
            cells.append(cell(content, label, detail, background))
        return sheet(self.p, file, title, columns, cells, used, size)

    def apart(self, prefix: str, items, size) -> list[Board]:
        """One board per piece: the canvas does not show a board heavier than about 2 MB, and some animations are."""
        boards = []
        for name, label, detail, background in items:
            boards.append(self.pieces(f"{prefix}-{name.split('-', 1)[1].replace('mascot-', '')}.dc.html", label, "minmax(0,1fr)", [(name, label, detail, background)], size))
        return boards

    # 02

    def identity(self) -> list[list[Board]]:
        icon = lambda name, label: (f"animation-icon-{name}", label, "", "#fff")
        drawn = sorted(n for n in self.p.paths if n.startswith("line-icon-"))
        names = "".join(f'<div style="display:flex;flex-direction:column;align-items:center;gap:6px;min-width:0">{picture(self.p, n)}'
                        f'<span style="font-size:11px;line-height:1.25;color:{SECONDARY};text-align:center;overflow-wrap:anywhere">{n[10:]}</span></div>' for n in drawn)
        body = f'<div style="height:100%;box-sizing:border-box;padding:60px 36px 36px;display:grid;grid-template-columns:repeat(9,minmax(0,1fr));grid-auto-rows:1fr;gap:22px 14px">{names}</div>'
        return [[
            self.pieces("02-Logo.dc.html", "Logo", "repeat(3,minmax(0,1fr))", [
                ("logo-app-icon", "Icône de l’app", "La mascotte est un curseur de texte", SURFACE),
                ("logo-menu-bar", "Barre des menus", "Une seule couleur, celle du Mac", SURFACE),
                ("logo-menu-bar-recording", "Réunion en cours", "Un point rouge, rien d’autre", SURFACE)], size=(1000, 380)),
            self.pieces("02-Celebrations.dc.html", "Célébrations", "repeat(3,minmax(0,1fr))", [
                ("animation-flame", "Série", "Jours d’affilée", "#fff"), ("animation-goal-check", "Objectif du jour", "Se trace une fois", "#fff"),
                ("animation-confetti", "Niveau gagné", "Une fois, après la dictée", "#fff")], size=(1000, 380)),
            *self.apart("02-Mascotte", [
            ("animation-mascot-idle", "Au repos", "Accueil", "#fff"), ("animation-mascot-happy", "Contente", "Objectif atteint", "#fff"),
            ("animation-mascot-sleepy", "Endormie", "Rien dicté aujourd’hui", "#fff"), ("animation-mascot-writing", "Prend des notes", "Réunion en cours", "#fff"),
            ], (460, 380)),
        ], [
            self.pieces("02-Icones.dc.html", "Icônes animées", "repeat(5,minmax(0,1fr))", [
                icon("home", "Accueil"), icon("history", "Historique"), icon("meetings", "Réunions"), icon("insights", "Progression"), icon("style", "Plume, Ton"),
                icon("settings", "Réglages"), icon("privacy", "Confidentialité"), icon("dictation", "Dictée"), icon("correction", "Correction"), icon("account", "Compte"),
                icon("key", "Avancé"), icon("dictionary", "Mots"), icon("snippets", "Raccourcis")]),
            Board("02-Traits.dc.html", "Icônes au trait, dessinées pour Souffle", 1000, 660, document(1000, 660, body), set(drawn)),
        ]]

    # 03

    def components(self) -> list[list[Board]]:
        c = lambda names, label, detail="", background="#fff": ([f"component-{n}" for n in names], label, detail, background)
        return [[
            self.pieces("03-Boutons.dc.html", "Boutons", "repeat(2,minmax(0,1fr))", [
                c(["button-primary", "button-primary-disabled"], "Principal", "Un seul par écran · hauteur 44"),
                c(["button-secondary", "button-secondary-disabled"], "Secondaire", "Hauteur 44"),
                c(["button-row", "button-row-destructive"], "Dans une ligne", "Rouge quand il efface · hauteur 32"),
                c(["button-copy"], "Copier", "Au bout d’une ligne")], size=(1000, 480)),
            self.pieces("03-Touches.dc.html", "Touches et étiquettes", "repeat(2,minmax(0,1fr))", [
                c(["keycap-large", "keycap-large-pressed"], "Grande touche", "Relâchée, enfoncée"),
                c(["keycap-small", "keycap-small-pressed"], "Petite touche", "Dans un texte ou un champ"),
                c(["tag-neutral", "tag-lime", "tag-red", "tag-amber"], "Étiquettes", "Grise pour situer, en couleur pour un état"),
                c(["badge-france"], "Conçu en France", "Première ouverture et Réglages", SURFACE)], size=(1000, 480)),
            self.pieces("03-Choix.dc.html", "Choix", "repeat(2,minmax(0,1fr))", [
                c(["switch-on", "switch-off"], "Interrupteur", "Allumé, éteint"), c(["key-choice"], "Choix d’une touche"),
                c(["tab-size-choice"], "Choix en dessin", "Montrer plutôt qu’expliquer"), c(["choice-card"], "Carte de choix", "Avec son exemple"),
                c(["text-switcher"], "Onglets en texte", "Deux ou trois contenus"), c(["search-field", "search-field-filled"], "Recherche", "Au repos, remplie")], size=(1000, 820)),
            self.pieces("03-Cartes.dc.html", "Cartes et lignes", "minmax(0,1fr)", [
                c(["section-switcher"], "Parties d’une page", "L’icône s’anime au choix"), c(["row-group"], "Lignes de réglage"),
                c(["setting-warning"], "Avertissement", "Ce qui cloche, et où le régler"), c(["stat-card", "surface-card"], "Cartes", "Forte, simple, validée")], size=(1000, 1000)),
        ]]

    # 04 and 05

    def first_run(self) -> list[list[Board]]:
        steps = ["Compte", "Micro", "Accessibilité", "Parler", "Réécrire", "Corriger", "C’est prêt"]
        slug = ["Compte", "Micro", "Accessibilite", "Parler", "Reecrire", "Corriger", "Pret"]
        tops = [115, 167, 219, 310, 362, 413, 485]
        boards = []
        for i, title in enumerate(steps):
            following = {f"04-{slug[j]}.dc.html": (18, tops[j], 214, 50) for j in range(7)}
            boards.append(screen(self.p, f"04-{slug[i]}.dc.html", f"{i + 1} · {title}", f"onboarding-{i + 1}", following))
        states = [("Envoi", "Envoi du lien", "sending"), ("Lien", "Lien envoyé", "sent"), ("Code-faux", "Code faux", "wrong-code"), ("Connecte", "Connecté", "signed-in")]
        tried = [self.plain(f"04-{f}.dc.html", t, n) for f, t, n in [
            ("Parler-ecrit", "Parler · c’est écrit", "onboarding-4-written"), ("Parler-touche", "Parler · la touche sert déjà", "onboarding-4-conflicts"),
            ("Reecrire-fait", "Réécrire · c’est réécrit", "onboarding-5-rewritten"), ("Corriger-active", "Corriger · activée", "onboarding-6-on")]]
        return [boards[:3], boards[3:], tried, [self.plain(f"04-Etat-{f}.dc.html", f"Compte · {t}", f"onboarding-1-{n}") for f, t, n in states]]

    def dictate(self) -> list[list[Board]]:
        state = lambda name, label, detail: (f"pill-{name}", label, detail, DESK)
        return [self.apart("05-Pastille", [
            state("listening", "Écoute", "L’onde suit la voix, la bouche aussi"), state("hands-free", "Mains libres", "Deux appuis rapides"),
            state("command", "Commande", "La parole est une consigne"), state("processing", "Mise en forme", "Elle regarde de côté et d’autre"),
            state("inserted", "Collé", "Elle saute, la coche se trace"), state("warning", "Avertissement", "Ce qui cloche, en une ligne")], (600, 320))]

    # 06 to 09

    def home(self) -> list[list[Board]]:
        return [[self.window("Main.dc.html", "Accueil", "home-home", {"06-Historique.dc.html": (890, 342, 70, 26)}),
                 self.window("06-Historique.dc.html", "Historique", "home-history"), self.window("06-Progression.dc.html", "Progression", "home-progress"),
                 self.plain("06-Repliee.dc.html", "Barre latérale repliée", "home-collapsed")],
                [self.window("06-Mise-a-jour.dc.html", "Une nouvelle version est sortie", "home-update"),
                 self.window("06-Mise-a-jour-gratuit.dc.html", "Nouvelle version, en formule gratuite", "home-update-free")],
                [self.plain("06-Accueil-grand.dc.html", "Accueil, grande fenêtre", "home-home-large"),
                 self.plain("06-Decouvrir.dc.html", "Accueil, « À découvrir »", "home-discoveries"),
                 self.plain("06-Progression-entiere.dc.html", "Progression, page entière et jour survolé", "home-progress-hover")]]

    def plume(self) -> list[list[Board]]:
        return [[self.window("07-Mots.dc.html", "Mots", "home-plume-words", PLUME), self.window("07-Raccourcis.dc.html", "Raccourcis", "home-plume-shortcuts", PLUME),
                 self.window("07-Ton.dc.html", "Ton", "home-plume-tone", PLUME)],
                [self.window("07-Mots-remplis.dc.html", "Mots, une liste commencée", "home-plume-words-filled", PLUME),
                 self.window("07-Raccourcis-remplis.dc.html", "Raccourcis, deux ajoutés", "home-plume-shortcuts-filled", PLUME)]]

    def search(self) -> list[list[Board]]:
        return [[self.plain("08-Ouverture.dc.html", "À l’ouverture", "palette-empty"), self.plain("08-Resultats.dc.html", "Résultats", "palette-results"),
                 self.plain("08-Rien.dc.html", "Rien trouvé", "palette-nothing")]]

    def correction(self) -> list[list[Board]]:
        piece = lambda name, label, detail="": (f"live-correction-{name}", label, detail, DESK)
        return [[self.pieces("09-Modes.dc.html", "Les trois modes, en mouvement", "repeat(3,minmax(0,1fr))", [
                     ("correction-suggestion", "Suggestion", "Par défaut", "#fff"), ("correction-discreet", "Discrète", "Un simple soulignement", "#fff"),
                     ("correction-onDemand", "Sur demande", "Rien tant que vous n’appuyez pas", "#fff")], size=(1000, 360)),
                 self.pieces("09-Pieces.dc.html", "Au-dessus de vos apps", "repeat(2,minmax(0,1fr))", [
                     piece("suggestion-tab", "Suggestion", "Barré en rouge, ajouté en citron"), piece("hover-card", "Mot survolé", "Le pourquoi, en un mot"),
                     piece("suggestion-right-option", "Sans Tab", "La touche de correction"), piece("copied", "Remplacement impossible", "Le texte est copié")], size=(1140, 560))],
                [self.pieces("09-Champ.dc.html", "Dans un champ", "repeat(2,minmax(0,1fr))", [
                     ("live-correction-underlines", "Mots soulignés", "Le survol dit pourquoi", "#F4F4F1"), ("live-correction-flash", "Juste après", "Le mot corrigé s’éclaire", "#F4F4F1")], size=(1500, 320))]]

    # 10

    def meetings(self) -> list[list[Board]]:
        tab = lambda names, label, detail="": ([f"recording-tab-{n}" for n in names], label, detail, SCREEN_EDGE)
        window = lambda file, title, name: self.plain(f"10-Fenetre-{file}.dc.html", title, f"call-window-{name}")
        return [[self.pieces("10-Languette.dc.html", "La languette, au bord de l’écran", "repeat(4,minmax(0,1fr))", [
                     tab(["offer"], "Un appel commence", "Elle propose"), tab(["pill"], "Elle se fait petite", "Après quelques secondes"),
                     tab(["hover"], "Survolée", "Les gestes"), tab(["paused", "paused-hover"], "En pause"),
                     tab(["lost-pill", "lost"], "Réseau coupé", "Elle le dit seule"), tab(["saving"], "Fin de la réunion"),
                     tab(["end-question"], "Réunion oubliée", "Après 3 minutes sans un mot"), tab(["notes-ready"], "Compte rendu prêt"), tab(["not-saved"], "Non enregistrée")], size=(1480, 860)),
                 window("Notes", "Petite fenêtre · Mes notes", "notes"), window("Direct", "En direct", "live"),
                 window("Questions", "Questions", "questions"), window("Question", "Une réponse", "question"), window("Pause", "En pause, vide", "paused-empty")],
                [self.window("10-Liste.dc.html", "Liste", "home-meetings", {"10-Compte-rendu.dc.html": (284, 291, 672, 75)}),
                 self.window("10-Compte-rendu.dc.html", "Compte rendu", "home-meeting-detail", MEETING),
                 self.window("10-Mes-notes.dc.html", "Mes notes", "home-meeting-detail-notes", MEETING),
                 self.window("10-Questions.dc.html", "Questions", "home-meeting-detail-questions", MEETING),
                 self.window("10-Transcription.dc.html", "Transcription", "home-meeting-detail-transcript", MEETING)],
                [self.plain("10-Questions-grand.dc.html", "Grande fenêtre, les questions à côté", "home-meeting-detail-question-large"),
                 self.window("10-Reponse.dc.html", "Une réponse", "home-meeting-detail-question", MEETING)],
                [self.pieces("10-Menu.dc.html", "Le menu d’une réunion", "repeat(2,minmax(0,1fr))", [
                     ("meeting-menu-standard", "Standard", "Le style de toutes les réunions", DESK),
                     ("meeting-menu-short", "Court", "Pour celle-ci, ou pour les suivantes", DESK)], size=(860, 520)),
                 self.window("10-Court.dc.html", "Compte rendu court", "home-meeting-report-short", MEETING),
                 self.window("10-Detaille.dc.html", "Compte rendu détaillé", "home-meeting-report-detailed", MEETING),
                 self.window("10-A-ma-facon.dc.html", "Compte rendu à ma façon", "home-meeting-report-custom", MEETING)],
                [self.window("10-Vide.dc.html", "Pas encore de réunion", "home-meetings-empty"), self.window("10-En-cours.dc.html", "En cours", "home-meeting-recording"),
                 self.window("10-Ecriture.dc.html", "Compte rendu en écriture", "home-meeting-notes-writing"), self.window("10-Echec.dc.html", "Compte rendu en échec", "home-meeting-notes-failed")]]

    # 11 to 14

    def settings(self) -> list[list[Board]]:
        return [[self.window("11-Dictee.dc.html", "Dictée", "settings-dictation", SETTINGS), self.window("11-Correction.dc.html", "Correction", "settings-correction", SETTINGS),
                 self.window("11-Reunions.dc.html", "Réunions", "settings-meetings", SETTINGS), self.window("11-Compte.dc.html", "Compte", "settings-account", SETTINGS)],
                [self.plain("11-Dictee-entiere.dc.html", "Dictée, page entière", "settings-dictation-content"),
                 self.plain("11-Reunions-style.dc.html", "Réunions, page entière", "settings-meetings-on-content"),
                 self.plain("11-Reunions-facon.dc.html", "Réunions, « À ma façon »", "settings-meetings-custom-content"),
                 self.pieces("11-Choix.dc.html", "Un choix ouvert", "minmax(0,1fr)", [("select-menu", "Garder les réunions", "Le même menu partout", DESK)], size=(400, 360))],
                [self.window("11-Avance.dc.html", "Avancé", "settings-advanced", SETTINGS),
                 self.plain("11-Correction-entiere.dc.html", "Correction, page entière", "settings-correction-content")]]

    def account(self) -> list[list[Board]]:
        state = lambda file, title, name: self.plain(f"12-{file}.dc.html", title, f"account-{name}")
        return [[self.window("12-Essai.dc.html", "Essai, 12 jours", "home-trial-12-days"), self.window("12-Dernier-jour.dc.html", "Essai, dernier jour", "home-trial-last-day"),
                 self.window("12-Feuille.dc.html", "Fin de l’essai", "home-offers-trial-ended")],
                [self.window("12-Gratuit.dc.html", "Formule gratuite", "home-free-offers"), self.window("12-Gratuit-bientot.dc.html", "Formule gratuite, bientôt utilisée", "home-free-low"),
                 self.window("12-Gratuit-fini.dc.html", "Semaine utilisée", "home-free-used-up"), self.window("12-Semaine.dc.html", "Semaine utilisée, la feuille", "home-offers-week-used-up")],
                [self.window("12-Offres.dc.html", "Les offres, demandées", "home-offers-asked"), self.window("12-Merci.dc.html", "Paiement confirmé", "home-offers-thanks"),
                 self.window("12-Carte-refusee.dc.html", "Carte refusée", "home-card-refused"), self.window("12-Abonne.dc.html", "Abonné", "settings-account-active")],
                [self.window("12-Quatorze-jours.dc.html", "Abonné depuis moins de 14 jours", "settings-account-first-days"), self.window("12-Resilier.dc.html", "Résilier", "leaving-stop"),
                 self.window("12-Resilie.dc.html", "Résilié", "leaving-stopped"), self.window("12-Reprendre.dc.html", "Résilié, on peut reprendre", "settings-account-ending")],
                [self.window("12-Rester.dc.html", "Resté à moitié prix", "leaving-stayed"), self.window("12-Renoncer.dc.html", "Renoncer dans les 14 jours", "leaving-withdraw"),
                 self.window("12-Rembourse.dc.html", "Remboursé", "leaving-withdrawn"), self.window("12-Remboursement.dc.html", "Remboursement en cours", "leaving-withdrawn-pending"),
                 self.window("12-Compte-remboursement.dc.html", "Compte, remboursement en cours", "settings-account-refund-pending"), self.window("12-Resilier-echec.dc.html", "Résilier, pas abouti", "leaving-stop-failed")],
                [state("Deconnecte", "Déconnecté", "signed-out"), state("Lien", "Lien envoyé", "link-sent"), state("Code-faux", "Code faux", "link-sent-wrong-code"), state("Hors-ligne", "Hors ligne", "unreachable")],
                [state("Connecte", "Connecté", "signed-in"), state("Ami", "Compte offert", "signed-in-friend"), state("Suppression", "Suppression en échec", "delete-failed"), state("Compte-gratuit", "Formule gratuite", "free")]]

    def privacy(self) -> list[list[Board]]:
        return [[self.window("13-Confidentialite.dc.html", "Confidentialité", "home-privacy"),
                 self.plain("13-Entiere.dc.html", "Page entière, réunions comprises", "home-privacy-content-meetings")]]

    # 16 and 17

    def opinion(self) -> list[list[Board]]:
        sheet = lambda file, title, name: self.window(f"16-{file}.dc.html", title, f"feedback-{name}")
        return [[sheet("Avis", "Votre avis", "written"), sheet("Merci", "C’est envoyé", "sent"), sheet("Dictee-fausse", "Signaler une dictée, depuis l’historique", "dictation")],
                [sheet("Echec", "Envoi raté, rien n’est perdu", "failed"), sheet("Sans-compte", "Sans compte, sans adresse", "no-account")]]

    def office(self) -> list[list[Board]]:
        pages = [("Aujourd-hui", "Aujourd’hui"), ("Retours", "Retours"), ("Personnes", "Personnes"), ("Performance", "Performance")]
        computer = [screen(self.p, f"17-{file}.dc.html", title, f"office-{file.lower()}", OFFICE) for file, title in pages]
        phone = [self.plain(f"17-{file}-Telephone.dc.html", f"{title}, sur téléphone", f"office-{file.lower()}-telephone") for file, title in pages]
        return [computer[:2], computer[2:], [self.plain("17-Connexion.dc.html", "Connexion", "office-connexion")], phone]

    def menu(self) -> list[list[Board]]:
        """Drawn here: macOS draws the real menu. Labels from AppDelegate, LiveCorrectionMenu and RecordingMenu."""
        def line(text, key="", muted=False, chosen=False):
            colour, back = ("#fff", "#2F7CF6") if chosen else (("#A3A69E" if muted else INK), "transparent")
            return (f'<div style="display:flex;justify-content:space-between;gap:28px;padding:4px 12px;border-radius:7px;background:{back};color:{colour};white-space:nowrap">'
                    f'<span>{html.escape(text)}</span><span style="opacity:.55">{key}</span></div>')
        rule = '<div style="height:1px;margin:5px 12px;background:rgba(20,20,20,.12)"></div>'
        menu = lambda lines, x, y: (f'<div style="position:absolute;left:{x}px;top:{y}px;padding:6px;border-radius:13px;background:rgba(252,252,251,.96);'
                                    f'box-shadow:0 12px 36px rgba(20,20,20,.22),0 0 0 .5px rgba(20,20,20,.18);font:400 13.5px/1.45 -apple-system,system-ui,sans-serif">{"".join(lines)}</div>')
        bar = lambda x, w, name: (f'<div style="position:absolute;left:{x}px;top:36px;width:{w}px;height:30px;border-radius:9px;background:rgba(255,255,255,.75)"></div>'
                                  f'<img src="img/{name}.png" width="18" height="18" alt="" style="position:absolute;left:{x + 16}px;top:42px">')
        label = lambda x, text: f'<div style="position:absolute;left:{x}px;top:374px;font-weight:600;font-size:13px">{text}</div>'
        end = [rule, line("Réglages…", "⌘,"), line("Quitter Souffle", "⌘Q")]
        correction = "Correction en direct : suggestion"
        body = (bar(36, 560, "logo-menu-bar") + menu([line("Ouvrir Souffle", "⌘O"), line("Enregistrer une réunion"), rule, line(correction, "›", chosen=True)] + end, 36, 74)
                + menu([line("Pause pendant 1 heure"), line("Jamais dans Mail"), rule, line("Ne plus corriger avec Tab"), line("Régler la correction…")], 336, 142)
                + bar(650, 310, "logo-menu-bar-recording")
                + menu([line("Ouvrir Souffle", "⌘O"), line("Enregistrement · 12:04", muted=True), line("Mes notes"), line("Mettre en pause"), line("Arrêter l’enregistrement"), rule, line(correction, "›")] + end, 650, 74)
                + label(36, "Au repos, la correction ouverte") + label(650, "Pendant une réunion"))
        return [[Board("14-Menu.dc.html", "Le menu de Souffle", 1000, 420, document(1000, 420, body, background=DESK), {"logo-menu-bar", "logo-menu-bar-recording"})]]
