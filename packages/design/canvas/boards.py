"""The HTML of one board of the design canvas: a real screen, or a sheet of labelled pieces.

Every picture comes from the Mac app (`apps/macos/scripts/render-design.sh`) or from the back office, at 2 pixels per point.
"""
import html
import struct
from dataclasses import dataclass, field
from pathlib import Path

INK, SECONDARY, MUTED, BORDER, SURFACE = "#141414", "#5C5F58", "#A3A69E", "#E2E5DD", "#F4F5F1"
# The background that the app's renderer puts behind the recording tab: its pieces stick to the right edge, as on a screen.
SCREEN_EDGE = "#DBDBDB"


# The back office, photographed by apps/admin/scripts/photograph.mjs.
OFFICE = Path(__file__).parent / "office"


@dataclass
class Board:
    file: str
    title: str
    width: int
    height: int
    markup: str = ""
    images: set = field(default_factory=set)


class Pictures:
    """The rendered images, by name, with their size in points."""

    def __init__(self, render_dir: Path, sprites: dict):
        folders = [render_dir / "screens", render_dir / "pieces", OFFICE]
        self.paths = {p.stem: p for folder in folders for p in folder.glob("*.png")}
        self.sprites = sprites

    def size(self, name: str) -> tuple[int, int]:
        with open(self.paths[name], "rb") as file:
            width, height = struct.unpack(">II", file.read(24)[16:24])
        return width // 2, height // 2


def document(width: int, height: int, body: str, css: str = "", background: str = "#fff") -> str:
    return f"""<!doctype html>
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
body{{margin:0}}
a{{color:inherit}}
img{{display:block}}
@media (prefers-reduced-motion: reduce){{.play{{animation:none !important}}}}
{css}</style>
</helmet>
<div style="width:{width}px;height:{height}px;margin:0 auto;box-sizing:border-box;position:relative;overflow:hidden;background:{background};color:{INK};font-family:Inter,system-ui,sans-serif;font-size:14px;line-height:1.45">
{body}
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{width},"height":{height}}}}}'>
class Component extends DCLogic {{ renderVals() {{ return {{}} }} }}
</script>
</body>
</html>
"""


def screen(pictures: Pictures, file: str, title: str, name: str, links: dict | None = None, window: bool = False) -> Board:
    """One real screen at its real size. `links`: board file -> (x, y, width, height) of what is clicked to get there."""
    width, height = pictures.size(name)
    body = f'<img src="img/{name}.png" width="{width}" height="{height}" alt="{html.escape(title)}">'
    if window:
        body += "".join(f'<span style="position:absolute;left:{x}px;top:9px;width:12px;height:12px;border-radius:6px;background:{c}"></span>'
                        for x, c in ((14, "#FF5F57"), (34, "#FEBC2E"), (54, "#28C840")))
    for target, (x, y, w, h) in (links or {}).items():
        if target != file:
            body += f'<a href="{target}" aria-label="{target[3:-8]}" style="position:absolute;left:{x}px;top:{y}px;width:{w}px;height:{h}px;border-radius:10px"></a>'
    return Board(file, title, width, height, document(width, height, body), {name})


def picture(pictures: Pictures, name: str, scale: float = 1) -> str:
    width, height = pictures.size(name)
    return f'<img src="img/{name}.png" width="{width * scale:g}" height="{height * scale:g}" alt="">'


def animation(pictures: Pictures, name: str) -> str:
    """A sprite sheet played with two stepped CSS animations: along the row, then from row to row."""
    s = pictures.sprites[name]
    w, h, columns, rows, seconds = (s[k] for k in ("width", "height", "columns", "rows", "seconds"))
    moves = [f"across-{w} {seconds / rows:.4f}s steps({columns},jump-none) infinite"]
    if rows > 1:
        moves.append(f"down-{h}-{rows} {seconds:.4f}s steps({rows},jump-none) infinite")
    still = seconds < 0.5 and name.startswith("pill")
    play = "" if still else f"animation:{','.join(moves)};"
    return (f'<div class="play" style="width:{w}px;height:{h}px;background:url(img/{name}.png) 0 0/{w * columns}px {h * rows}px no-repeat;{play}"></div>')


def keyframes(pictures: Pictures) -> str:
    rules = set()
    for s in pictures.sprites.values():
        rules.add(f"@keyframes across-{s['width']}{{from{{background-position-x:0}}to{{background-position-x:-{s['width'] * (s['columns'] - 1)}px}}}}")
        if s["rows"] > 1:
            rules.add(f"@keyframes down-{s['height']}-{s['rows']}{{from{{background-position-y:0}}to{{background-position-y:-{s['height'] * (s['rows'] - 1)}px}}}}")
    return "\n".join(sorted(rules)) + "\n"


def cell(content: str, label: str, detail: str = "", background: str = "#fff") -> str:
    """A piece, centred, its name under it."""
    note = f'<div style="color:{SECONDARY};font-size:12px">{detail}</div>' if detail else ""
    place = ("flex-direction:column;align-items:flex-end;justify-content:center;padding:18px 0" if background == SCREEN_EDGE
             else "align-items:center;justify-content:center;align-content:center;flex-wrap:wrap;padding:18px")
    return (f'<figure style="margin:0;display:flex;flex-direction:column;gap:10px;min-width:0">'
            f'<div style="flex:1;overflow:hidden;display:flex;gap:12px;{place};border-radius:16px;border:1px solid {BORDER};background:{background}">{content}</div>'
            f'<figcaption style="font-size:13px"><div style="font-weight:600">{label}</div>{note}</figcaption></figure>')


def sheet(pictures: Pictures, file: str, title: str, columns: str, cells: list[str], used: list[str], size=(1000, 660)) -> Board:
    """A board of cells on a grid. `columns`: the CSS grid columns."""
    body = (f'<div style="height:100%;box-sizing:border-box;padding:36px;display:grid;gap:24px;grid-template-columns:{columns};grid-auto-rows:1fr">'
            f'{"".join(cells)}</div>')
    css = keyframes(pictures) if any(n in pictures.sprites for n in used) else ""
    return Board(file, title, *size, document(*size, body, css), set(used))
