"""The home page, whole."""
from boards import Board
from site_closing import CLOSING_CSS, closing, prices
from site_hero import HERO_CSS, hero
from site_people import PEOPLE_CSS, audience, habit, trust
from site_pieces import page
from site_products import PRODUCTS_CSS, correction, dictation, meetings, promise
from site_sections import SECTIONS_CSS, apps, french, race

HEIGHT = 12910


def home() -> Board:
    body = "".join((hero(), apps(), race(), french(), audience(), promise(), dictation(), correction(), meetings(), trust(), habit(), prices(), closing()))
    css = HERO_CSS + SECTIONS_CSS + PEOPLE_CSS + PRODUCTS_CSS + CLOSING_CSS
    return page("Site-Accueil.dc.html", "L’accueil, en entier", body, css, height=HEIGHT, images={"home-meeting-detail-large"})


def boards() -> list[list[Board]]:
    return [[home()]]
