"""The boards of the public site: its built pages (`apps/web/dist`), as a visitor gets them, each whole in one file.

On a computer board the page follows its window, like the real one. A phone board keeps the phone's drawing whatever its size,
and its links lead to the other phone boards. Heights come from `apps/web/scripts/heights.mjs`, in the render folder.
"""
import base64
import json
import re
from pathlib import Path

from boards import Board

SITE = Path(__file__).resolve().parents[3] / "apps/web/dist"
COMPUTER, PHONE = 1440, 390
# page, board, title. A new page of the site: one line here. The names never change: links and comments hold to them.
PAGES = [
    ("index", "Accueil", "L’accueil, en entier"),
    ("dictee", "Dictee", "La dictée"),
    ("correction", "Correction", "La correction en direct"),
    ("reunions", "Reunions", "Les réunions"),
    ("tarifs", "Tarifs", "Les tarifs"),
    ("blog", "Blog", "Le blog"),
    ("blog/majuscules-accentuees-mac", "Article", "Article : les majuscules accentuées"),
    ("blog/a-ou-a", "Article-A", "Article : « a » ou « à »"),
    ("blog/guillemets-francais-mac", "Article-Guillemets", "Article : les guillemets français"),
    ("pourquoi-souffle", "Pourquoi", "Pourquoi Souffle ?"),
    ("telecharger", "Telecharger", "Télécharger"),
    ("windows", "Windows", "Souffle sur Windows"),
    ("resilier", "Resilier", "Résilier votre contrat"),
    ("confidentialite", "Confidentialite", "Confidentialité"),
    ("conditions", "Conditions", "Conditions"),
    ("mentions-legales", "Mentions", "Mentions légales"),
    ("404", "Envolee", "Page introuvable"),
]
# Les polices voyagent dans chaque planche (fonts.py), sous leur vrai nom.
FONTS = ':root{--font-inter:"Inter",system-ui,sans-serif;--font-bricolage:"Bricolage Grotesque",system-ui,sans-serif}'


def file_of(name: str, width: int) -> str:
    return f"Site-{name}{'-Telephone' if width == PHONE else ''}.dc.html"


def block_end(css: str, start: int) -> int:
    """Where the block opened at `start` closes."""
    depth = 0
    for match in re.compile(r"[{}]").finditer(css, start):
        depth += 1 if match[0] == "{" else -1
        if depth == 0:
            return match.end()
    raise ValueError("a block of the style sheet never closes")


def drawn_for(css: str, width: int) -> str:
    """The style sheet at one width, for good: its width conditions answered, its window units counted."""
    written, position = [], 0
    for match in re.finditer(r"@media ([^{]+)\{", css):
        limit = re.search(r"\(width<=(\d+)px\)", match[1])
        if not limit:
            continue
        end = block_end(css, match.end() - 1)
        other = re.sub(r"( and )?\(width<=\d+px\)( and )?", "", match[1]).strip()
        inside = css[match.end():end - 1]
        written.append(css[position:match.start()])
        if width <= int(limit[1]):
            written.append(f"@media {other}{{{inside}}}" if other else inside)
        position = end
    return re.sub(r"([\d.]+)vw", lambda m: f"{float(m[1]) * width / 100:g}px", "".join(written) + css[position:])


def data_of(address: str) -> str:
    path = SITE / address.lstrip("/")
    return f"data:image/{path.suffix[1:]};base64,{base64.b64encode(path.read_bytes()).decode()}"


def styles(head: str) -> str:
    """Every rule of the page, in its order, without the fonts."""
    sheets = re.findall(r'<link rel="stylesheet" href="([^"]+)">|<style>(.*?)</style>', head, flags=re.S)
    rules = [(SITE / link.lstrip("/")).read_text() if link else style for link, style in sheets]
    return FONTS + "\n".join(rule for rule in rules if "@font-face" not in rule)


def body_of(html: str, width: int) -> str:
    """What the page shows, with its pictures inside and its links leading from board to board."""
    boards = {"/" if page == "index" else f"/{page}": file_of(name, width) for page, name, _ in PAGES}
    body = re.search(r"<body[^>]*>(.*)</body>", html, flags=re.S)[1]
    body = re.sub(r"<script.*?</script>", "", body, flags=re.S)
    body = re.sub(r'\s(srcset|sizes|loading|decoding|fetchpriority)="[^"]*"', "", body)
    # The film is too heavy for a board: its first picture stands for it, and the block's own buttons.
    body = re.sub(r"<(?:source|track)[^>]*>", "", body)
    body = re.sub(r'poster="(/[^"]+)"', lambda m: f'poster="{data_of(m[1])}"', body)
    body = re.sub(r'src="(/[^"]+)"', lambda m: f'src="{data_of(m[1])}"', body)
    return re.sub(r'href="(/[^"#]*)"', lambda m: f'href="{boards.get(m[1], "#")}"', body)


def board(page: str, name: str, title: str, width: int, height: int) -> Board:
    html = (SITE / f"{page}.html").read_text()
    css = styles(html.split("</head>")[0])
    if width == PHONE:
        css = f"{drawn_for(css, PHONE)}\n.page{{width:{PHONE}px;overflow:clip}}"
        title = f"{title}, sur téléphone"
    markup = f"""<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
/*fonts*/
{css}
</style>
</helmet>
{body_of(html, width)}
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{width},"height":{height}}}}}'>
class Component extends DCLogic {{ renderVals() {{ return {{}} }} }}
</script>
</body>
</html>
"""
    return Board(file_of(name, width), title, width, height, markup)


def boards(render: Path) -> list[list[Board]]:
    heights = json.loads((render / "site-heights.json").read_text())
    return [[board(page, name, title, width, heights[page][str(width)]) for page, name, title in PAGES] for width in (COMPUTER, PHONE)]
