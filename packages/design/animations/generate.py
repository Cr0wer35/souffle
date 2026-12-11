"""Souffle's own Lottie animations, written from code: original shapes, no third-party asset licence.

Run: python3 scripts/animations/generate.py  (writes Resources/Animations/*.json)
Check: Souffle --render-animations <dir> Resources/Animations  (frames as PNG)
"""

import math
import os
import random

from lottie import (
    EASE_OUT,
    animated,
    animation,
    ellipse,
    fill,
    group,
    hex_color,
    null_layer,
    path,
    rect,
    shape_layer,
    shape_transform,
    static,
    stroke,
    transform,
    trim,
    write,
)

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "..", "apps", "macos", "Resources", "Animations")

LIME_200 = hex_color("D6FA9C")
LIME_400 = hex_color("9DE833")
LIME_600 = hex_color("64AB0C")
LIME_950 = hex_color("192E05")
INK = hex_color("141414")
WHITE = hex_color("FFFFFF")
BLUSH = hex_color("FF9EB5")
ORANGE = hex_color("FFB454")
ORANGE_DEEP = hex_color("FF7A1A")
YELLOW = hex_color("FFE07A")

SIZE = 200
FEET = (
    100,
    172,
)  # the mascot's rig sits on its feet: squash and stretch happen from the ground


# MARK: - Mascot pieces (coordinates relative to the rig, origin at the feet)


def body():
    """A soft gumdrop with a little speech-bubble tail: a breath that talks."""
    drop = path(
        [[0, -70], [60, -4], [0, 48], [-60, -4]],
        [[-38, 0], [0, -38], [44, 0], [0, 30]],
        [[38, 0], [0, 30], [-44, 0], [0, -38]],
        closed=True,
    )
    tail = path(
        [[-34, 34], [-58, 52], [-14, 44]],
        [[0, 0], [8, -2], [-10, 4]],
        [[-6, 10], [10, 4], [0, 0]],
        closed=True,
    )
    # Separate fills: in one group the opposite windings of the two paths leave a hole where they overlap.
    return group([group([tail, fill(LIME_400)]), group([drop, fill(LIME_400)])], shape_transform(position=(0, -50)))


def highlight():
    """Light from the top left: volume without drawing a muzzle."""
    return group([ellipse((30, 16)), fill(WHITE, 45)], shape_transform(position=(-26, -100), rotation=-24))


def breeze(phase_start):
    """Two lines of wind beside the head, drawn on then off: what makes it a breath, not a ball."""

    def line(y, length, delay):
        curve = path(
            [[0, 0], [length, 0], [length + 10, -10]],
            [[0, 0], [-length / 3, 0], [0, 6]],
            [[length / 3, 0], [8, 0], [0, 0]],
        )
        draw = animated([(phase_start + delay, 0), (phase_start + delay + 40, 100)], EASE_OUT)
        erase = animated([(phase_start + delay + 60, 0), (phase_start + delay + 100, 100)], EASE_OUT)
        return group([curve, trim(draw, erase), stroke(LIME_600, 5)], shape_transform(position=(54, y)))

    return group([line(-112, 26, 0), line(-96, 18, 14)])


def cheeks():
    def cheek(x):
        return group([ellipse((14, 8)), fill(LIME_600, 35)], shape_transform(position=(x, -44)))

    return group([cheek(-34), cheek(34)])


def open_eyes(blink_scale=None):
    def eye(x):
        return group(
            [group([ellipse((14, 19)), fill(INK)]), group([ellipse((5, 5), (3, -4)), fill(WHITE)])],
            shape_transform(position=(x, -60), scale=blink_scale or (100, 100)),
        )

    return [eye(-20), eye(20)]


def happy_eyes():
    def arc(x):
        return group(
            [path([[-7, 3], [0, -4], [7, 3]], [[0, 0], [-4, 0], [0, 0]], [[0, 0], [4, 0], [0, 0]]), stroke(INK, 4.5)],
            shape_transform(position=(x, -60)),
        )

    return [arc(-20), arc(20)]


def closed_eyes():
    def line(x):
        return group(
            [path([[-7, 0], [7, 0]], [[0, 0], [-3, 3]], [[3, 3], [0, 0]]), stroke(INK, 4)],
            shape_transform(position=(x, -56)),
        )

    return [line(-20), line(20)]


def smile(width=8, depth=6):
    return group(
        [path([[-width, 0], [width, 0]], [[0, 0], [-width / 2, depth]], [[width / 2, depth], [0, 0]]), stroke(INK, 4)],
        shape_transform(position=(0, -40)),
    )


def shadow(scale):
    return shape_layer(
        "shadow",
        [group([ellipse((96, 12)), fill(LIME_950, 10)])],
        transform(position=(100, 176), scale=scale),
        index=99,
    )


def rig(scale, position, rotation=0):
    return null_layer("rig", transform(position=position, scale=scale, rotation=rotation), index=1)


def mascot_layers(face, extras=()):
    """Face on top of the body, both parented to the rig (index 1). `extras` sit behind the body."""
    face_layer = shape_layer("face", face, transform(), index=10, parent=1)
    body_layer = shape_layer("body", [highlight(), body()], transform(), index=11, parent=1)
    extras_layer = shape_layer("extras", list(extras), transform(), index=12, parent=1)
    return [face_layer, body_layer, extras_layer]


# MARK: - Mascot animations


def mascot_idle():
    """Breathes slowly, floats a little, blinks once: alive while waiting."""
    frames = 240
    breath = animated(
        [
            (0, [100, 100]),
            (60, [104, 97]),
            (120, [100, 100]),
            (180, [104, 97]),
            (240, [100, 100]),
        ]
    )
    float_y = animated(
        [(0, list(FEET)), (120, [FEET[0], FEET[1] - 3]), (240, list(FEET))]
    )
    blink = animated(
        [(0, [100, 100]), (150, [100, 100]), (154, [100, 10]), (158, [100, 100])]
    )
    layers = [rig(breath, float_y)]
    layers += mascot_layers([*open_eyes(blink), smile(), cheeks()], extras=[breeze(20)])
    layers.append(
        shadow(animated([(0, [100, 100]), (120, [94, 94]), (240, [100, 100])]))
    )
    return animation("mascot-idle", SIZE, SIZE, frames, layers)


def sparkle(x, y, delay, size=14):
    star = path(
        [
            [0, -size],
            [size * 0.25, -size * 0.25],
            [size, 0],
            [size * 0.25, size * 0.25],
            [0, size],
            [-size * 0.25, size * 0.25],
            [-size, 0],
            [-size * 0.25, -size * 0.25],
        ],
        closed=True,
    )
    scale = animated(
        [(delay, [0, 0]), (delay + 10, [110, 110]), (delay + 22, [0, 0])], EASE_OUT
    )
    return group(
        [star, fill(YELLOW)],
        shape_transform(
            position=(x, y),
            scale=scale,
            rotation=animated([(delay, 0), (delay + 22, 90)]),
        ),
    )


def mascot_happy():
    """Squashes, jumps, eyes turn into smiles, sparkles pop: a dictation pasted, a goal reached."""
    frames = 72
    scale = animated(
        [
            (0, [100, 100]),
            (8, [112, 86]),
            (18, [92, 110]),
            (34, [100, 100]),
            (44, [108, 92]),
            (54, [100, 100]),
        ],
        EASE_OUT,
    )
    jump = animated(
        [
            (0, list(FEET)),
            (8, list(FEET)),
            (26, [FEET[0], FEET[1] - 38]),
            (42, list(FEET)),
        ]
    )
    layers = [rig(scale, jump, rotation=animated([(8, 0), (26, -6), (42, 0)]))]
    layers += mascot_layers([*happy_eyes(), smile(10, 9), cheeks()], extras=[breeze(0)])
    layers.insert(
        1,
        shape_layer(
            "sparkles",
            [
                sparkle(-70, -120, 12),
                sparkle(72, -130, 18, 11),
                sparkle(80, -70, 24, 9),
            ],
            transform(),
            index=5,
            parent=1,
        ),
    )
    layers.append(shadow(animated([(0, [100, 100]), (26, [60, 60]), (42, [100, 100])])))
    return animation("mascot-happy", SIZE, SIZE, frames, layers)


def floating_z(x, delay, size):
    letter = path([[-size, -size], [size, -size], [-size, size], [size, size]])
    position = animated([(delay, [x, -104]), (delay + 90, [x + 22, -150])])
    opacity = animated(
        [(delay, 0), (delay + 15, 90), (delay + 70, 90), (delay + 90, 0)]
    )
    return group(
        [letter, stroke(LIME_600, 4)],
        shape_transform(position=position, opacity=opacity),
    )


def mascot_sleepy():
    """Eyes closed, slow breath, a few z float up: the streak is waiting for today's dictation."""
    frames = 240
    breath = animated([(0, [100, 100]), (120, [103, 96]), (240, [100, 100])])
    layers = [rig(breath, list(FEET))]
    layers.insert(
        1,
        shape_layer(
            "z",
            [floating_z(48, 0, 7), floating_z(56, 80, 5), floating_z(44, 160, 6)],
            transform(),
            index=5,
            parent=1,
        ),
    )
    layers += mascot_layers([*closed_eyes(), smile(5, 3), cheeks()])
    layers.append(shadow(static([100, 100])))
    return animation("mascot-sleepy", SIZE, SIZE, frames, layers)


# MARK: - Streak flame


def flame():
    """Flickers in a loop next to the streak count."""
    frames = 60
    # A teardrop: sharp tip on top, round belly, smooth sides (tangents aligned on each side point).
    outer = path(
        [[0, -46], [24, 8], [0, 34], [-24, 8]],
        [[-10, 18], [0, -16], [14, 0], [0, 14]],
        [[10, 18], [0, 14], [-14, 0], [0, -16]],
        closed=True,
    )
    inner = path(
        [[0, -14], [12, 14], [0, 30], [-12, 14]],
        [[-5, 9], [0, -8], [7, 0], [0, 7]],
        [[5, 9], [0, 7], [-7, 0], [0, -8]],
        closed=True,
    )
    flicker = animated(
        [
            (0, [100, 100]),
            (15, [94, 108]),
            (30, [104, 96]),
            (45, [96, 106]),
            (60, [100, 100]),
        ]
    )
    sway = animated([(0, -3), (30, 3), (60, -3)])
    layers = [
        shape_layer(
            "inner",
            [group([inner, fill(YELLOW)])],
            transform(
                position=(50, 62),
                scale=animated(
                    [
                        (0, [100, 100]),
                        (20, [90, 112]),
                        (40, [106, 94]),
                        (60, [100, 100]),
                    ]
                ),
            ),
            index=1,
        ),
        shape_layer(
            "outer",
            [group([outer, fill(ORANGE)])],
            transform(position=(50, 62), anchor=(0, 30), scale=flicker, rotation=sway),
            index=2,
        ),
    ]
    layers[0]["ks"]["a"] = static([0, 30])
    layers[0]["ks"]["p"] = static([50, 92])
    layers[1]["ks"]["p"] = static([50, 92])
    return animation("flame", 100, 100, frames, layers)


# MARK: - Confetti


def confetti():
    """A burst of lime and ink paper, falling with gravity: achievements and daily goal."""
    frames = 96
    rng = random.Random(7)  # fixed seed: the same burst on every build
    colors = [LIME_400, LIME_600, LIME_200, INK, YELLOW, BLUSH]
    pieces = []
    for index in range(26):
        angle = rng.uniform(-math.pi * 0.95, -math.pi * 0.05)
        speed = rng.uniform(140, 260)
        dx, dy = math.cos(angle) * speed, math.sin(angle) * speed
        start = (150, 170)
        peak = (start[0] + dx * 0.8, start[1] + dy * 0.8)
        end = (start[0] + dx * 1.1, start[1] + dy * 0.4 + 220)
        delay = rng.randint(0, 6)
        shape = ellipse((9, 9)) if index % 3 == 0 else rect((7, 12), radius=2)
        position = animated(
            [(delay, list(start)), (delay + 26, list(peak)), (frames, list(end))],
            EASE_OUT,
        )
        spin = animated([(delay, rng.uniform(0, 180)), (frames, rng.uniform(360, 900))])
        opacity = animated(
            [(delay, 0), (delay + 2, 100), (frames - 20, 100), (frames, 0)]
        )
        pieces.append(
            group(
                [shape, fill(colors[index % len(colors)])],
                shape_transform(position=position, rotation=spin, opacity=opacity),
            )
        )
    return animation(
        "confetti",
        300,
        300,
        frames,
        [shape_layer("confetti", pieces, transform(), index=1)],
    )


# MARK: - Daily goal reached: a check drawn in a ring


def goal_check():
    frames = 48
    ring = group(
        [
            ellipse((70, 70)),
            stroke(LIME_600, 7),
            trim(animated([(0, 0), (22, 100)], EASE_OUT)),
        ]
    )
    check = group(
        [
            path([[-14, 2], [-4, 12], [16, -10]]),
            stroke(LIME_950, 7),
            trim(animated([(18, 0), (34, 100)], EASE_OUT)),
        ]
    )
    pop = animated([(30, [100, 100]), (38, [112, 112]), (48, [100, 100])], EASE_OUT)
    return animation(
        "goal-check",
        100,
        100,
        frames,
        [
            shape_layer(
                "check", [check], transform(position=(50, 50), scale=pop), index=1
            ),
            shape_layer(
                "ring",
                [ring, group([ellipse((70, 70)), fill(LIME_200, 60)])],
                transform(position=(50, 50), scale=pop),
                index=2,
            ),
        ],
    )


ANIMATIONS = {
    "mascot-idle": mascot_idle,
    "mascot-happy": mascot_happy,
    "mascot-sleepy": mascot_sleepy,
    "flame": flame,
    "confetti": confetti,
    "goal-check": goal_check,
}


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name, build in ANIMATIONS.items():
        write(build(), os.path.join(OUT, f"{name}.json"))
        print(f"wrote {name}.json")
