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


def menu(ground: str = "transparent", mark: str = LIME) -> str:
    products = [("Dictée", "Parlez, le texte s’écrit là où est le curseur.", "M5 5v14M9 12h2M14 8v8M19 10v4"),
                ("Correction en direct", "Les fautes se corrigent pendant que vous tapez.", "M4 7h12M4 12h8M13 17l3 3 5-6"),
                ("Réunions", "La transcription et le compte rendu, sans robot dans l’appel.", "M4 5h16v11H11l-4 4v-4H4zM8 10.5h8")]
    rows = "".join(f'<a class="product" href="#"><span class="tile"><svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="{GREEN}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="{d}"/></svg></span>'
                   f'<span><b style="font-size:17px">{name}</b><br><span style="color:{SECONDARY}">{text}</span></span></a>' for name, text, d in products)
    return (f'<nav style="position:absolute;z-index:9;left:0;right:0;top:0;height:84px;padding:0 48px;display:flex;align-items:center;gap:36px;font-size:16px;font-weight:550;background:{ground}">'
            f'<span style="display:flex;align-items:center;gap:10px;{DISPLAY};font-weight:700;font-size:26px;letter-spacing:-.02em;margin-right:auto">{mascot(34, feet=False, skin=mark)}souffle</span>'
            f'<div class="products"><a href="#" aria-haspopup="true">Produits <svg class="arrow" viewBox="0 0 12 12" width="12" height="12" fill="none" stroke="{INK}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 4l4 4 4-4"/></svg></a><div class="drop">{rows}</div></div>'
            f'<a href="#">Tarifs</a><a href="#">Confidentialité</a>'
            f'<a href="#" class="get" style="padding:12px 20px;font-size:16px">Télécharger</a></nav>')


SHARED_CSS = f"""
a{{text-decoration:none}}
a:focus-visible{{outline:3px solid {GREEN};outline-offset:3px}}
::selection{{background:{LIME_200}}}
.get{{display:inline-block;background:{INK};color:#fff;border-radius:999px;padding:20px 32px;font-weight:600;font-size:19px;transition:transform .25s cubic-bezier(.16,1,.3,1),background .2s}}
.get:hover{{transform:translateY(-2px) scale(1.02);background:{GREEN}}}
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


def page(file: str, title: str, body: str, css: str, background: str = "#fff", height: int = HEIGHT) -> Board:
    return Board(file, title, WIDTH, height, document(WIDTH, height, body, SHARED_CSS + css, background))
