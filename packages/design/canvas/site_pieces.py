"""What every page of the public site shares: the mascot in SVG, the menu bar, the key, the pill. Moves are CSS only."""
import base64
from pathlib import Path

from boards import Board, INK, SECONDARY, document

HERE = Path(__file__).parent / "site"
WIDTH, HEIGHT = 1440, 900
LIME, LIME_200, LIME_300, GREEN = "#9DE833", "#D6FA9C", "#B9F363", "#192E05"
DISPLAY = "font-family:Bricolage Grotesque,system-ui,sans-serif"


def icon(name: str, size: int) -> str:
    """The icon of an app Souffle writes in."""
    data = base64.b64encode((HERE / f"{name}.png").read_bytes()).decode()
    return f'<img src="data:image/png;base64,{data}" width="{size}" height="{size}" alt="{name}">'


def mascot(height: int, mouth: str = "smile", extra: str = "", feet: bool = True, skin: str = LIME) -> str:
    """The text cursor itself, same drawing as packages/design/animations: it breathes from the ground, and blinks."""
    mouths = {"smile": '<path d="M-7 70q7 6 14 0" fill="none" stroke="#141414" stroke-width="4" stroke-linecap="round"/>',
              "blow": '<ellipse class="play blow" cx="17" cy="72" rx="6" ry="7" fill="#141414"/>'}
    look = 8 if mouth == "blow" else 0
    ground = f'<ellipse cx="0" cy="154" rx="35" ry="5" fill="{GREEN}" opacity=".12"/>' if feet else ""
    return (f'<svg viewBox="-40 -8 80 168" height="{height}" style="overflow:visible;display:block;{extra}" aria-hidden="true">{ground}'
            f'<g class="play breathe"><rect x="-32" y="0" width="64" height="150" rx="32" fill="{skin}"/>'
            f'<ellipse cx="-16" cy="26" rx="6" ry="13" fill="#fff" opacity=".45"/>'
            f'<g class="play blink" transform="translate({look} 0)"><ellipse cx="-12" cy="50" rx="6.5" ry="9" fill="{INK}"/><ellipse cx="12" cy="50" rx="6.5" ry="9" fill="{INK}"/>'
            f'<circle cx="-10" cy="46" r="2.3" fill="#fff"/><circle cx="14" cy="46" r="2.3" fill="#fff"/></g>{mouths[mouth]}</g></svg>')


APPLE = "M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"
WINDOWS = "M0 3.449 9.75 2.1v9.451H0m10.949-9.602L24 0v11.4H10.949M0 12.6h9.75v9.451L0 20.699M10.949 12.6H24V24l-12.9-1.801"


def glyph(path: str, size: int) -> str:
    return f'<svg viewBox="0 0 24 24" width="{size}" height="{size}" fill="currentColor" aria-hidden="true"><path d="{path}"/></svg>'


SEND = '<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 15V3M7 8l5-5 5 5M5 13v7h14v-7"/></svg>'


def downloads() -> str:
    """The page knows the visitor's machine and puts its button first. Windows does not exist yet, and says so.

    On a phone nothing can be installed: the button opens the phone's own share sheet, and no address is asked."""
    return (f'<span class="downloads"><a href="#" class="get">{glyph(APPLE, 24)}Télécharger pour Mac</a>'
            f'<a href="#" class="get later">{glyph(WINDOWS, 20)}Windows, bientôt</a>'
            f'<a href="#" class="get send">{SEND}Envoyer le lien sur mon Mac</a></span>')


PRODUCTS = [("Dictée", "Parlez, le texte s’écrit là où est le curseur.", "M5 5v14M9 12h2M14 8v8M19 10v4", "Site-Dictee.dc.html"),
            ("Correction en direct", "Les fautes se corrigent pendant que vous tapez.", "M4 7h12M4 12h8M13 17l3 3 5-6", "Site-Correction.dc.html"),
            ("Réunions", "La transcription et le compte rendu, sans robot dans l’appel.", "M4 5h16v11H11l-4 4v-4H4zM8 10.5h8", "Site-Reunions.dc.html")]


def tile(drawing: str) -> str:
    """The sign of a product: the same in the menu and on its own panel."""
    return (f'<span class="tile"><svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="{GREEN}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="{drawing}"/></svg></span>')


def styled(css: str) -> str:
    """`$lime` and its friends, in CSS written without doubled braces."""
    names = {"$lime2": LIME_200, "$lime3": LIME_300, "$lime": LIME, "$green": GREEN, "$ink": INK, "$grey": SECONDARY, "$display": DISPLAY,
             "$out": "cubic-bezier(.16,1,.3,1)"}
    for name, value in names.items():
        css = css.replace(name, value)
    return css


def menu(ground: str = "transparent", mark: str = LIME) -> str:
    rows = "".join(f'<a class="product" href="{file}">{tile(drawing)}<span><b style="font-size:17px">{name}</b><br><span style="color:{SECONDARY}">{text}</span></span></a>' for name, text, drawing, file in PRODUCTS)
    return (f'<nav class="nav" style="background:{ground}"><a href="Site-Accueil.dc.html" style="display:flex;align-items:center;gap:10px;{DISPLAY};font-weight:700;font-size:26px;letter-spacing:-.02em;margin-right:auto">{mascot(34, feet=False, skin=mark)}souffle</a>'
            f'<div class="products wide"><a href="#" aria-haspopup="true">Produits <svg class="arrow" viewBox="0 0 12 12" width="12" height="12" fill="none" stroke="{INK}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 4l4 4 4-4"/></svg></a><div class="drop">{rows}</div></div>'
            f'<a href="Site-Tarifs.dc.html" class="wide">Tarifs</a><a href="Site-Blog.dc.html" class="wide">Blog</a>'
            f'<a href="#" class="get wide" style="padding:12px 20px;font-size:16px;gap:9px">{glyph(APPLE, 18)}Télécharger</a>'
            f'<details class="pocket phone"><summary>Menu</summary><div>{rows}<a class="tariffs" href="Site-Tarifs.dc.html">Tarifs</a><a class="tariffs" href="Site-Blog.dc.html">Blog</a></div></details></nav>')


SHARED_CSS = f"""
body{{overflow-x:clip}}
.phone,.get.send{{display:none}}
.nav{{position:absolute;z-index:9;left:0;right:0;top:0;height:84px;padding:0 48px;display:flex;align-items:center;gap:36px;font-size:16px;font-weight:550}}
a{{text-decoration:none}}
a:focus-visible{{outline:3px solid {GREEN};outline-offset:3px}}
::selection{{background:{LIME_200}}}
.downloads{{display:inline-flex;gap:12px}}
.get{{display:inline-flex;align-items:center;gap:12px;background:{INK};color:#fff;border-radius:999px;padding:20px 32px;font-weight:600;font-size:19px;transition:transform .25s cubic-bezier(.16,1,.3,1),background .2s}}
.get:hover{{transform:translateY(-2px) scale(1.02);background:{GREEN}}}
.get.later{{background:#fff;color:{INK};box-shadow:inset 0 0 0 2px {INK}}}
.get.later:hover{{background:{LIME_200}}}
.products{{position:relative}}
.products>a{{display:inline-flex;align-items:center;gap:7px;padding:24px 0}}
.arrow{{transition:transform .25s cubic-bezier(.16,1,.3,1)}}
.products:hover .arrow,.products:focus-within .arrow{{transform:rotate(180deg)}}
.drop{{position:absolute;top:64px;left:50%;width:430px;margin-left:-215px;padding:10px;box-sizing:border-box;background:#fff;border-radius:26px;box-shadow:0 24px 60px -12px rgba(25,46,5,.28),0 2px 6px rgba(25,46,5,.08);font-weight:450;font-size:14.5px;opacity:0;visibility:hidden;transform:translateY(-10px) scale(.97);transform-origin:50% 0;transition:opacity .18s,transform .3s cubic-bezier(.16,1,.3,1),visibility .18s}}
.products:hover .drop,.products:focus-within .drop{{opacity:1;visibility:visible;transform:none}}
.product{{display:flex;gap:16px;align-items:center;padding:14px;border-radius:18px;transition:background .15s}}
.product:hover{{background:#F6FEE7}}
.tile{{flex:none;width:54px;height:54px;border-radius:16px;background:{LIME_200};display:grid;place-items:center}}
.breathe{{transform-box:fill-box;transform-origin:50% 100%;animation:breathe 2.4s ease-in-out infinite}}
@keyframes breathe{{50%{{transform:scale(1.04,.97)}}}}
.blink ellipse,.blink circle{{transform-box:fill-box;transform-origin:50% 50%;animation:blink 4.8s infinite}}
@keyframes blink{{0%,30%,34%,88%,92%,100%{{transform:none}}32%,90%{{transform:scaleY(.1)}}}}
"""


def typeset(body: str) -> str:
    """French spacing: what belongs together never parts at the end of a line."""
    for pair in ("« ", " »", " ?", " !", " ;", " :", " €"):
        body = body.replace(pair, pair.replace(" ", "\u00a0"))
    return body


def page(file: str, title: str, body: str, css: str, background: str = "#fff", height: int = HEIGHT, images: set = frozenset()) -> Board:
    # Sur un écran plus large que la page, les rubans et les bandeaux vont jusqu'aux bords.
    markup = document(WIDTH, height, typeset(body), SHARED_CSS + css, background).replace("position:relative;overflow:hidden;", "position:relative;", 1)
    return Board(file, title, WIDTH, height, markup, set(images))
