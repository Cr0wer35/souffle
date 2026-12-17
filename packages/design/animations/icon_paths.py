"""The app's own icons as plain SVG paths, for the public site: the same drawings as the Lottie icons, at rest-selected
state (the deep-green line over its lime piece), on the 24-point grid.

Written by generate.py into apps/web/src/components/icons.ts; never edit that file by hand.
"""

import json


def _number(value):
    text = f"{value:.3f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def _point(x, y):
    return f"{_number(x)} {_number(y)}"


def _rect(item):
    width, height = item["s"]["k"]
    cx, cy = item["p"]["k"]
    r = min(item["r"]["k"], width / 2, height / 2)
    x, y = cx - width / 2, cy - height / 2
    arc = f"A{_number(r)} {_number(r)} 0 0 1 "
    return (
        f"M{_point(x + r, y)}H{_number(x + width - r)}{arc}{_point(x + width, y + r)}"
        f"V{_number(y + height - r)}{arc}{_point(x + width - r, y + height)}"
        f"H{_number(x + r)}{arc}{_point(x, y + height - r)}"
        f"V{_number(y + r)}{arc}{_point(x + r, y)}Z"
    )


def _ellipse(item):
    width, height = item["s"]["k"]
    cx, cy = item["p"]["k"]
    rx, ry = width / 2, height / 2
    arc = f"A{_number(rx)} {_number(ry)} 0 1 0 "
    return (
        f"M{_point(cx - rx, cy)}{arc}{_point(cx + rx, cy)}{arc}{_point(cx - rx, cy)}Z"
    )


def _path(item):
    shape = item["ks"]["k"]
    points, ins, outs = shape["v"], shape["i"], shape["o"]
    segments = list(zip(range(len(points) - 1), range(1, len(points))))
    if shape["c"]:
        segments.append((len(points) - 1, 0))
    d = f"M{_point(*points[0])}"
    for start, end in segments:
        out, into = outs[start], ins[end]
        if out == [0, 0] and into == [0, 0]:
            d += f"L{_point(*points[end])}"
        else:
            first = (points[start][0] + out[0], points[start][1] + out[1])
            second = (points[end][0] + into[0], points[end][1] + into[1])
            d += f"C{_point(*first)} {_point(*second)} {_point(*points[end])}"
    return d + ("Z" if shape["c"] else "")


DRAW = {"rc": _rect, "el": _ellipse, "sh": _path}


def _shapes(group):
    return [DRAW[item["ty"]](item) for item in group["it"] if item["ty"] in DRAW]


def paths(animation):
    """{lines, piece}: the stroked line and the lime piece of one icon, each a list of SVG path data."""
    line_group, piece_group = animation["layers"][0]["shapes"]
    return {"lines": _shapes(line_group), "piece": _shapes(piece_group)}


def typescript(animations):
    icons = {
        animation["nm"].removeprefix("icon-"): paths(animation)
        for animation in animations
    }
    body = json.dumps(icons, indent=2, ensure_ascii=False)
    return (
        "// Written by `make animations` (packages/design/animations/icon_paths.py) from the app's own icons: never edit.\n"
        "// Each icon on a 24-point grid: `lines` stroked in deep green, `piece` filled in lime, drawn under the lines.\n\n"
        "export interface IconPaths {\n  lines: string[];\n  piece: string[];\n}\n\n"
        f"export const ICONS = {body} as const satisfies Record<string, IconPaths>;\n\n"
        "export type IconName = keyof typeof ICONS;\n"
    )
