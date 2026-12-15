"""Builds the design canvas « Souffle, le design »: four pages (design system, app, back office, public site), each laid out in
numbered sections like a Figma file. One page loads only its own boards: the whole canvas on one page froze the Mac (Mathis, 2026-12-15).

    python3 build.py <render dir> <current canvas.json> <out dir>

`render dir` is filled by `make canvas`: the app's pictures and the heights of the site's pages. `current canvas.json` is the live one: boards that this script
does not make (interactive mock-ups, archives, anything added by hand) keep their place. `out dir`/project is then published.
"""
import base64
import json
import re
import shutil
import sys
from pathlib import Path

import foundations
import site_boards
import todo_boards
from app_boards import App
from boards import Board, Pictures
from fonts import Fonts

ROOT = Path(__file__).resolve().parents[3]
PAGES = [("souffle", "Design system"), ("app", "App"), ("office", "Back-office"), ("site", "Site public")]
GAP, ROW_GAP, MARGIN, TITLE_ROOM, SECTION_GAP = 80, 120, 80, 150, 200
COLUMNS = 3
SITE = "15 · Le site public"
TALLEST = 8000  # the editor cuts a taller board when it saves; a site page scrolls in full once it fills the window
MADE_HERE = re.compile(r"^(Main|Site-.*|\d\d-.*)\.dc\.html$")


def sections(app: App, render: Path) -> list[tuple[str, str, list[list[Board]]]]:
    """(page, section, rows of boards), page by page."""
    tokens = ROOT / "packages/design/tokens.json"
    return [
        ("souffle", "01 · Fondations", [[foundations.colours(tokens), foundations.typography(), foundations.shapes(), foundations.rules()]]),
        ("souffle", "02 · Mascotte et icônes", app.identity()),
        ("souffle", "03 · Composants", app.components()),
        ("app", "04 · Première ouverture", app.first_run()),
        ("app", "05 · Dicter", app.dictate()),
        ("app", "06 · Accueil, historique, progression", app.home()),
        ("app", "07 · Plume", app.plume()),
        ("app", "08 · Recherche partout", app.search()),
        ("app", "09 · Correction en direct", app.correction()),
        ("app", "10 · Réunions", app.meetings()),
        ("app", "11 · Réglages", app.settings()),
        ("app", "12 · Compte et essai", app.account()),
        ("app", "13 · Confidentialité", app.privacy()),
        ("app", "14 · Menu de la barre", app.menu()),
        ("app", "16 · Votre avis", app.opinion()),
        ("app", "18 · À construire : résilier, renoncer", todo_boards.boards()),
        ("office", "17 · Back-office (chiffres inventés)", app.office()),
        ("site", SITE, site_boards.boards(render)),
    ]


def split(heights: list[int], count: int) -> list[int]:
    """The column of each section, kept in order, so that the tallest column is as short as possible."""
    def columns(limit: int) -> list[int]:
        column, used, result = 0, 0, []
        for height in heights:
            if used and used + height > limit:
                column, used = column + 1, 0
            used += height + SECTION_GAP
            result.append(column)
        return result
    return next(c for limit in range(max(heights), sum(heights) + SECTION_GAP * len(heights), 20) if (c := columns(limit))[-1] < count)


def tallest(row: list[Board]) -> int:
    return min(max(b.height for b in row), TALLEST)


def place(plan) -> tuple[dict, dict]:
    """Page by page: sections in columns, all as wide as the widest, read from top to bottom; inside, rows of boards."""
    boards, notes = {}, {}
    files = [b.file for _, _, rows in plan for row in rows for b in row]
    if twice := {f for f in files if files.count(f) > 1}:
        raise SystemExit(f"two boards with the same name: {sorted(twice)}")
    index = 0
    for page, _ in PAGES:
        here = [(name, rows) for p, name, rows in plan if p == page]
        index = place_page(page, here, index, boards, notes)
    return boards, notes


def place_page(page: str, plan, index: int, boards: dict, notes: dict) -> int:
    wide = {name: max(sum(b.width for b in row) + GAP * (len(row) - 1) for row in rows) + 2 * MARGIN for name, rows in plan}
    width = max(wide.values())
    heights = [TITLE_ROOM + sum(tallest(row) + ROW_GAP for row in rows) - ROW_GAP + MARGIN for _, rows in plan]
    columns = split(heights, min(COLUMNS, len(plan)))
    tops = {}
    for (name, rows), height, column in zip(plan, heights, columns):
        index += 1
        left, top = column * (width + SECTION_GAP), tops.get(column, 0)
        y = top + TITLE_ROOM
        for row in rows:
            x = left + MARGIN
            for board in row:
                boards[board.file] = {"x": x, "y": y, "w": board.width, "h": min(board.height, TALLEST), "title": board.title, "page": page}
                if name == SITE:
                    boards[board.file] |= {"expand": "fill", "is_interactive": True}
                x += board.width + GAP
            y += tallest(row) + ROW_GAP
        notes[f"section-{index:02d}"] = {"kind": "section", "x": left, "y": top, "w": width, "h": height, "name": name, "page": page}
        tops[column] = top + height + SECTION_GAP
    return index


def merge(canvas: dict, boards: dict, notes: dict) -> dict:
    ours = {p for p, _ in PAGES}
    kept = {f: b for f, b in canvas["boards"].items() if f in boards or b["page"] not in ours or not MADE_HERE.match(f)}
    merged = {f: kept.get(f, {}) | boards.get(f, {}) for f in [*boards, *(f for f in kept if f not in boards)]}
    other_notes = {k: n for k, n in canvas["notes"].items() if not k.startswith("section-")}
    pages = [{"id": p, "name": name} for p, name in PAGES] + [p for p in canvas["pages"] if p["id"] not in ours]
    return canvas | {"pages": pages, "launch": {"view": "canvas", "page": "souffle"}, "boards": merged, "order": list(merged), "notes": notes | other_notes}


def check(canvas: dict) -> None:
    """No board may cover another one on the same page."""
    items = list(canvas["boards"].items())
    for i, (a, p) in enumerate(items):
        for b, q in items[i + 1:]:
            if p["page"] == q["page"] and p["x"] < q["x"] + q["w"] and q["x"] < p["x"] + p["w"] and p["y"] < q["y"] + q["h"] and q["y"] < p["y"] + p["h"]:
                raise SystemExit(f"{a} covers {b}")


def with_pictures(board: Board, pictures: Pictures) -> str:
    """The board's HTML with its pictures inside: one file per board to publish, instead of hundreds of images."""
    markup = board.markup
    for name in board.images:
        data = base64.b64encode(pictures.paths[name].read_bytes()).decode()
        markup = markup.replace(f"img/{name}.png", f"data:image/png;base64,{data}")
    return markup


def main(render: Path, current: Path, out: Path) -> None:
    canvas = json.loads(current.read_text())
    sprites = {s["name"]: s for s in json.loads((render / "pieces/sprites.json").read_text())}
    pictures = Pictures(render, sprites)
    plan = sections(App(pictures), render)
    merged = merge(canvas, *place(plan))
    check(merged)

    project = out / "project"
    shutil.rmtree(project, ignore_errors=True)
    project.mkdir(parents=True)
    made = [b for _, _, rows in plan for row in rows for b in row if b.markup]
    fonts = Fonts(made)
    for board in made:
        (project / board.file).write_text(fonts.inside(board, with_pictures(board, pictures)))
    (project / "canvas.json").write_text(json.dumps(merged, ensure_ascii=False, indent=1))
    links = {t for _, _, rows in plan for row in rows for b in row for t in re.findall(r'href="([^"#:]+)"', b.markup)}
    missing = links - set(merged["boards"])
    if missing:
        raise SystemExit(f"links to boards that do not exist: {sorted(missing)}")
    heavy = [p.name for p in project.glob("*.dc.html") if p.stat().st_size > 2_000_000]
    if heavy:
        raise SystemExit(f"too heavy to show on the canvas: {heavy}")
    print(f"{len(list(project.glob('*.dc.html')))} boards in {project}")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*map(Path, sys.argv[1:]))
