"""The app's two fonts, inside each board that writes text with them.

The canvas shows a board in a frame that may not load a font file next to it: the titles fell back to Times, silently.
So each board carries the fonts in its own HTML, cut down to the characters that the boards use. Needs `fonttools` and `brotli`.
"""
import base64
import html
import io
import re
from pathlib import Path

from fontTools import subset

FOLDER = Path(__file__).resolve().parents[3] / "apps/macos/Resources/Fonts"
FAMILIES = {"Inter": ("InterVariable.ttf", "100 900"), "Bricolage Grotesque": ("BricolageGrotesque.ttf", "200 800")}


def text(markup: str) -> str:
    """What a reader sees on the board, without its tags, styles and scripts."""
    return html.unescape(re.sub(r"<(style|script)\b.*?</\1>|<[^>]+>", "", markup, flags=re.S)).strip()


class Fonts:
    def __init__(self, boards: list):
        characters = "".join(sorted(set("".join(text(b.markup) for b in boards))))
        self.faces = {family: self.face(family, characters) for family in FAMILIES}

    @staticmethod
    def face(family: str, characters: str) -> str:
        file, weights = FAMILIES[family]
        options = subset.Options(flavor="woff2", layout_features=["*"])
        font = subset.load_font(str(FOLDER / file), options)
        subsetter = subset.Subsetter(options)
        subsetter.populate(text=characters)
        subsetter.subset(font)
        data = io.BytesIO()
        subset.save_font(font, data, options)
        source = base64.b64encode(data.getvalue()).decode()
        return f'@font-face{{font-family:"{family}";src:url("data:font/woff2;base64,{source}") format("woff2");font-weight:{weights}}}'

    def inside(self, board, markup: str) -> str:
        used = [f for f in FAMILIES if text(board.markup) and (f == "Inter" or f in board.markup)]
        return markup.replace("/*fonts*/", "\n".join(self.faces[f] for f in used))
