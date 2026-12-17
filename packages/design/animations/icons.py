"""Souffle's sidebar icons as Lottie: a deep-green line and one lime piece that pops in when the tab is selected.

Drawn on a 24-point grid (the design board "Icônes maison"), exported at 48 px. Progress 0 = at rest, line
only; progress 1 = selected, lime piece in place. Called by generate.py.
"""

from lottie import (
    EASE_OUT,
    animated,
    animation,
    ellipse,
    fill,
    group,
    hex_color,
    path,
    rect,
    shape_layer,
)
from lottie import shape_transform, stroke, transform

DEEP_GREEN = hex_color("192E05")
LIME = hex_color("9DE833")

SIZE = 48
FRAMES = 30
LINE = 2


def poly(*points, closed=False):
    return path([list(p) for p in points], closed=closed)


def rounded(x, y, width, height, radius):
    return rect((width, height), (x + width / 2, y + height / 2), radius)


def circle(cx, cy, r):
    return ellipse((2 * r, 2 * r), (cx, cy))


def icon(name, lines, accent, accent_center):
    """`lines`: shapes stroked in deep green; `accent`: shapes filled in lime, scaled from `accent_center`."""
    pop = animated(
        [(4, [0, 0]), (14, [118, 118]), (21, [94, 94]), (27, [100, 100])], EASE_OUT
    )
    accent_group = group(
        [*accent, fill(LIME)],
        shape_transform(position=accent_center, anchor=accent_center, scale=pop),
    )
    line_group = group([*lines, stroke(DEEP_GREEN, LINE)])
    bounce = animated(
        [(0, [100, 100]), (6, [88, 88]), (16, [108, 108]), (26, [100, 100])], EASE_OUT
    )
    layer = shape_layer(
        name,
        [
            line_group,
            accent_group,
        ],  # first drawn on top: the line stays over the lime piece
        transform(
            position=(SIZE / 2, SIZE / 2),
            anchor=(12, 12),
            scale={"a": 1, "k": scale_by_two(bounce)},
        ),
        index=1,
    )
    return animation(f"icon-{name}", SIZE, SIZE, FRAMES, [layer])


def scale_by_two(keyframes):
    """The grid is 24 points, the canvas 48 px: every scale value is doubled."""
    doubled = []
    for frame in keyframes["k"]:
        entry = dict(frame)
        entry["s"] = [value * 2 for value in frame["s"]]
        doubled.append(entry)
    return doubled


def home():
    roof_and_walls = poly((4, 11), (12, 4), (20, 11), (20, 21), (4, 21), closed=True)
    door = poly((10, 21), (10, 15), (14, 15), (14, 21))
    return icon("home", [roof_and_walls, door], [rounded(10, 15, 4, 6, 0.5)], (12, 18))


def insights():
    bars = [
        rounded(4, 12, 4, 8, 1.5),
        rounded(10, 8, 4, 12, 1.5),
        rounded(16, 4, 4, 16, 1.5),
    ]
    return icon("insights", bars, [rounded(10, 8, 4, 12, 1.5)], (12, 20))


def history():
    face = circle(12, 12, 8.5)
    hands = poly((12, 7.5), (12, 12), (15, 14))
    return icon("history", [face, hands], [circle(12, 12, 8.5)], (12, 12))


def dictionary():
    book = rounded(5, 4, 14, 17, 2)
    spine = poly((5, 17), (19, 17))
    ribbon = poly((12, 4), (12, 11), (14, 9.5), (16, 11), (16, 4), closed=True)
    return icon("dictionary", [book, spine], [ribbon], (14, 7))


def snippets():
    def bolt():
        return poly((13.5, 3), (6, 13.5), (11.5, 13.5), (10.5, 21), (18, 10.5), (12.5, 10.5), closed=True)

    return icon("snippets", [bolt()], [bolt()], (12, 12))


def style():
    def feather():
        return path(
            [[20, 4], [6.5, 16]],
            [[-2.5, 8.5], [1, -7.5]],
            [[-8, 0], [5.5, 0]],
            closed=True,
        )

    return icon("style", [feather(), poly((4, 20), (13, 11))], [feather()], (13, 10))


def settings():
    rails = [
        poly((4, 7), (12.5, 7)),
        poly((17.5, 7), (20, 7)),
        poly((4, 17), (6.5, 17)),
        poly((11.5, 17), (20, 17)),
    ]
    knobs = [circle(15, 7, 2.5), circle(9, 17, 2.5)]
    return icon("settings", [*rails, *knobs], [circle(15, 7, 2.5)], (15, 7))


def privacy():
    body = rounded(5, 10.5, 14, 10.5, 3)
    shackle = path(
        [[8, 10.5], [8, 8], [12, 4], [16, 8], [16, 10.5]],
        [[0, 0], [0, 0], [-2.2, 0], [0, -2.2], [0, 0]],
        [[0, 0], [0, -2.2], [2.2, 0], [0, 0], [0, 0]],
    )
    keyhole = poly((12, 15), (12, 17))
    return icon(
        "privacy", [body, shackle, keyhole], [rounded(5, 10.5, 14, 10.5, 3)], (12, 16)
    )



def correction():
    """Une phrase dont un mot est souligné en pointillé ; sélectionné, ce mot se surligne en citron, comme la
    correction appliquée dans la carte."""
    first_line = poly((4, 7.5), (20, 7.5))
    before = poly((4, 13), (8, 13))
    word = poly((12, 13), (20, 13))
    dots = [poly((x, 17.5), (x + 0.4, 17.5)) for x in (12.2, 15.8, 19.4)]
    highlight = rounded(10, 10, 12, 6, 2.5)
    return icon("correction", [first_line, before, word, *dots], [highlight], (16, 13))


def meetings():
    def bubble():
        return path(
            [[7, 4], [17, 4], [20, 7], [20, 13], [17, 16], [11, 16], [7, 20], [7, 16], [4, 13], [4, 7]],
            [[-1.7, 0], [0, 0], [0, -1.7], [0, 0], [1.7, 0], [0, 0], [0, 0], [0, 0], [0, 1.7], [0, 0]],
            [[0, 0], [1.7, 0], [0, 0], [0, 1.7], [0, 0], [0, 0], [0, 0], [-1.7, 0], [0, 0], [0, -1.7]],
            closed=True,
        )

    lines = [poly((8, 8.5), (16, 8.5)), poly((8, 12), (13, 12))]
    return icon("meetings", [bubble(), *lines], [bubble()], (12, 11))


def dictation():
    """Un micro : la capsule se remplit."""
    cup = path([[6, 11.5], [12, 17.5], [18, 11.5]], [[0, 0], [-3.3, 0], [0, 3.3]], [[0, 3.3], [3.3, 0], [0, 0]])
    foot = [poly((12, 17.5), (12, 20.5)), poly((9, 20.5), (15, 20.5))]
    return icon("dictation", [rounded(9, 3.5, 6, 11, 3), cup, *foot], [rounded(9, 3.5, 6, 11, 3)], (12, 9))


def account():
    """Une personne : la tête se remplit."""
    shoulders = path([[4.5, 20], [12, 13.8], [19.5, 20]], [[0, 0], [-4.4, 0], [-0.6, -3.6]], [[0.6, -3.6], [4.4, 0], [0, 0]])
    return icon("account", [circle(12, 7.5, 3.7), shoulders], [circle(12, 7.5, 3.7)], (12, 7.5))


def key():
    """Une clé : l'anneau se remplit."""
    shaft = poly((11.2, 12.8), (19.5, 4.5))
    teeth = [poly((16, 8), (18.5, 10.5)), poly((19.5, 4.5), (20.5, 5.5))]
    return icon("key", [circle(8, 16, 4.3), shaft, *teeth], [circle(8, 16, 4.3)], (8, 16))


ALL = [home, history, meetings, insights, dictionary, snippets, style, settings, privacy, correction, dictation,
       account, key]
