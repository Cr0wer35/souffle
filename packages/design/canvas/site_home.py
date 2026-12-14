"""The home page, whole."""
from boards import Board
from site_closing import CLOSING_CSS, farewell, prices, questions
from site_demo import DEMO_CSS
from site_hero import HERO_CSS, hero
from site_page_blog import article_page, blog_page
from site_page_correction import correction_page
from site_page_dictation import dictation_page
from site_page_meetings import meetings_page
from site_page_prices import prices_page
from site_page_why import why_page
from site_people import PEOPLE_CSS, audience, habit, trust
from site_phone import on_phone, responsive
from site_pieces import page
from site_products import PRODUCTS_CSS, correction, dictation, meetings, promise
from site_sections import SECTIONS_CSS, apps, french, race

HEIGHT = 13453


def home() -> Board:
    body = "".join((hero(), apps(), race(), french(), audience(), promise(), dictation(), correction(), meetings(), trust(), habit(), prices(), questions(), farewell()))
    css = HERO_CSS + SECTIONS_CSS + PEOPLE_CSS + PRODUCTS_CSS + DEMO_CSS + CLOSING_CSS
    return page("Site-Accueil.dc.html", "L’accueil, en entier", body, css, height=HEIGHT, images={"home-meeting-detail-large"})


def boards() -> list[list[Board]]:
    pages = [home(), dictation_page(), correction_page(), meetings_page(), prices_page(), blog_page(), article_page(), why_page()]
    return [[responsive(page) for page in pages], [on_phone(page, pages) for page in pages]]
