"""The home page, whole, and the sentences it could open with."""
from boards import Board
from site_closing import CLOSING_CSS, audience, closing, comparison, prices
from site_hero import HERO_CSS, hero
from site_pieces import DISPLAY, LIME, LIME_200, page
from site_sections import SECTIONS_CSS, apps, correction, dictation, french, meetings, race

HEIGHT = 9850
TITLES = [("Parlez en vrac.", "Souffle met au propre."), ("Dites-le.", "C’est déjà écrit."), ("Pensez tout haut.", "Souffle écrit."), ("Vous parlez.", "Le texte est prêt.")]


def home() -> Board:
    body = "".join((hero(), apps(), race(), french(), dictation(), correction(), meetings(), audience(), comparison(), prices(), closing()))
    return page("Site-Accueil.dc.html", "L’accueil, en entier", body, HERO_CSS + SECTIONS_CSS + CLOSING_CSS, height=HEIGHT)


def titles() -> Board:
    grounds = ("#fff", LIME_200, "#F6FEE7", LIME)
    cells = "".join(f'<div style="background:{ground};display:grid;place-items:center;text-align:center;{DISPLAY};font-weight:800;font-size:72px;line-height:1;letter-spacing:-.034em"><span>{one}<br>{two}</span></div>'
                    for ground, (one, two) in zip(grounds, TITLES))
    return page("Site-Titres.dc.html", "Quatre phrases d’ouverture", f'<div style="display:grid;grid-template-columns:1fr 1fr;grid-template-rows:1fr 1fr;height:100%">{cells}</div>', "", height=760)


def boards() -> list[list[Board]]:
    return [[home(), titles()]]
