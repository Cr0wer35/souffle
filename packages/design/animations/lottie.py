"""Minimal Lottie (bodymovin 5) writer: just what Souffle's own animations need.

Coordinates are in pixels, times in frames. Every helper returns plain dicts, dumped as JSON.
Spec reference: https://lottiefiles.github.io/lottie-docs/
"""

import json

EASE_OUT = ({"x": [0.33], "y": [1]}, {"x": [0.67], "y": [0]})  # (in, out) of a keyframe
EASE_IN_OUT = ({"x": [0.58], "y": [1]}, {"x": [0.42], "y": [0]})


def hex_color(value, alpha=1.0):
    value = value.lstrip("#")
    return [int(value[i : i + 2], 16) / 255 for i in (0, 2, 4)] + [alpha]


def static(value):
    return {"a": 0, "k": value}


def animated(keyframes, ease=EASE_IN_OUT):
    """keyframes: [(frame, value), ...]. Values may be numbers or lists."""
    k = []
    for index, (frame, value) in enumerate(keyframes):
        start = value if isinstance(value, list) else [value]
        entry = {"t": frame, "s": start}
        if index < len(keyframes) - 1:
            entry["i"], entry["o"] = ease
        k.append(entry)
    return {"a": 1, "k": k}


def transform(
    position=(0, 0), anchor=(0, 0), scale=(100, 100), rotation=0, opacity=100
):
    def prop(value, dims):
        if isinstance(value, dict):
            return value
        return static(list(value) if dims > 1 else value)

    return {
        "p": prop(position, 2),
        "a": prop(anchor, 2),
        "s": prop(scale, 2),
        "r": prop(rotation, 1),
        "o": prop(opacity, 1),
    }


def shape_transform(
    position=(0, 0), anchor=(0, 0), scale=(100, 100), rotation=0, opacity=100
):
    t = transform(position, anchor, scale, rotation, opacity)
    t["ty"] = "tr"
    return t


def ellipse(size, position=(0, 0)):
    return {"ty": "el", "s": static(list(size)), "p": static(list(position))}


def rect(size, position=(0, 0), radius=0):
    return {
        "ty": "rc",
        "s": static(list(size)),
        "p": static(list(position)),
        "r": static(radius),
    }


def path(vertices, ins=None, outs=None, closed=False):
    zeros = [[0, 0] for _ in vertices]
    return {
        "ty": "sh",
        "ks": static(
            {
                "c": closed,
                "v": [list(v) for v in vertices],
                "i": [list(v) for v in (ins or zeros)],
                "o": [list(v) for v in (outs or zeros)],
            }
        ),
    }


def fill(color, opacity=100):
    return {"ty": "fl", "c": static(color), "o": static(opacity), "r": 1}


def stroke(color, width, opacity=100):
    # lc 2 / lj 2: round caps and joins, the soft look of the whole app.
    return {
        "ty": "st",
        "c": static(color),
        "o": static(opacity),
        "w": static(width),
        "lc": 2,
        "lj": 2,
    }


def trim(end, start=None):
    return {"ty": "tm", "s": start or static(0), "e": end, "o": static(0), "m": 1}


def group(items, tr=None):
    return {"ty": "gr", "it": list(items) + [tr or shape_transform()]}


def shape_layer(name, shapes, ks, index, parent=None, start=0, end=None):
    layer = {
        "ty": 4,
        "nm": name,
        "ind": index,
        "ip": start,
        "op": end if end is not None else 99999,
        "st": 0,
        "sr": 1,
        "ks": ks,
        "shapes": list(shapes),
        "ao": 0,
        "bm": 0,
    }
    if parent is not None:
        layer["parent"] = parent
    return layer


def null_layer(name, ks, index, parent=None):
    layer = {
        "ty": 3,
        "nm": name,
        "ind": index,
        "ip": 0,
        "op": 99999,
        "st": 0,
        "sr": 1,
        "ks": ks,
        "ao": 0,
    }
    if parent is not None:
        layer["parent"] = parent
    return layer


def animation(name, width, height, frames, layers, fps=60):
    # Lottie draws the first layer on top: callers list layers front to back.
    return {
        "v": "5.7.4",
        "nm": name,
        "fr": fps,
        "ip": 0,
        "op": frames,
        "w": width,
        "h": height,
        "ddd": 0,
        "assets": [],
        "layers": layers,
    }


def circle_path(rx, ry=None, bottom_flatten=0.0):
    """Closed bezier circle (or ellipse) centred on 0,0, clockwise from the top."""
    ry = ry or rx
    k = 0.5523
    v = [[0, -ry], [rx, 0], [0, ry - bottom_flatten], [-rx, 0]]
    i = [[-rx * k, 0], [0, -ry * k], [rx * k * 1.15, 0], [0, ry * k]]
    o = [[rx * k, 0], [0, ry * k], [-rx * k * 1.15, 0], [0, -ry * k]]
    return path(v, i, o, closed=True)


def write(animation_dict, file_path):
    with open(file_path, "w") as handle:
        json.dump(animation_dict, handle, separators=(",", ":"))
