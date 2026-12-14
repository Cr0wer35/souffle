"""What the three product pages share: the top, the rhythm of the sections, the way out."""
from boards import Board
from site_closing import CLOSING_CSS, farewell
from site_demo import DEMO_CSS
from site_pieces import downloads, menu, page, styled
from site_products import PRODUCTS_CSS
from site_sections import SECTIONS_CSS


def top(title: str, text: str, demo: str, look: str) -> str:
    return f"""<header class="top {look}">{menu()}<div class="lead"><h1>{title}</h1><div><p>{text}</p>{downloads()}</div></div>{demo}</header>"""


def said(title: str, text: str) -> str:
    """The promise of a section and the sentence that explains it."""
    return f'<div class="said-why"><h2>{title}</h2><p>{text}</p></div>'


def product_page(file: str, title: str, sections: list[str], way_out: str, css: str, height: int, images: set = frozenset()) -> Board:
    body = "".join(sections) + farewell(way_out)
    return page(file, title, body, SECTIONS_CSS + PRODUCTS_CSS + DEMO_CSS + CLOSING_CSS + PAGE_CSS + css, height=height, images=images)


PAGE_CSS = styled("""
.top{position:relative;padding-top:84px}.top:has(.products:hover),.top:has(.products:focus-within){z-index:2}
.lead h1{margin:0;$display;font-weight:800;font-size:168px;line-height:.94;letter-spacing:-.042em}
.lead p{margin:0 0 34px;font-size:25px;line-height:1.45;letter-spacing:-.016em;text-wrap:balance}
.said-why{display:grid;grid-template-columns:1.5fr 1fr;gap:64px;align-items:end;margin-bottom:64px}
.said-why h2{font-size:96px}.said-why p{margin:0;font-size:22px;line-height:1.5;letter-spacing:-.012em;text-wrap:pretty}
.sec{padding:130px 72px 0}.sec.panel{margin:130px 24px 0;padding:88px 64px}
.sec+.end{margin-top:150px}
""")
