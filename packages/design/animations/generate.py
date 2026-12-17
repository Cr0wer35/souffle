"""Souffle's own Lottie animations, written from code: original shapes, no third-party asset licence.

Run: make animations  (writes apps/macos/Resources/Animations/*.json and the site's icons.ts)
Check: Souffle --render-animations <dir> apps/macos/Resources/Animations  (frames as PNG)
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
LIME_300 = hex_color("B9F363")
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
    """The text cursor itself, standing: a tall lime capsule. It is where the dictated text appears."""
    return group([rect((64, 150), (0, -75), radius=32), fill(LIME_400)])


def highlight():
    """Light from the top left: volume without drawing a muzzle."""
    return group([ellipse((12, 26)), fill(WHITE, 45)], shape_transform(position=(-16, -124)))


def puffs(phase_start):
    """Three little puffs of air leave the mouth and fade: what makes it a breath, not a bar."""

    def puff(delay, size, rise):
        t0 = phase_start + delay
        position = animated([(t0, [36, -84]), (t0 + 50, [64, -84 - rise])], EASE_OUT)
        scale = animated([(t0, [40, 40]), (t0 + 50, [120, 120])], EASE_OUT)
        opacity = animated([(t0, 0), (t0 + 12, 100), (t0 + 50, 0)])
        return group([ellipse((size, size)), fill(LIME_300)], shape_transform(position=position, scale=scale, opacity=opacity))

    return group([puff(0, 12, 14), puff(18, 16, 6), puff(36, 10, 20)])


def open_eyes(blink_scale=None):
    def eye(x):
        return group(
            [group([ellipse((13, 18)), fill(INK)]), group([ellipse((4.6, 4.6), (2, -4)), fill(WHITE)])],
            shape_transform(position=(x, -100), scale=blink_scale or (100, 100)),
        )

    return [eye(-12), eye(12)]


def happy_eyes():
    def arc(x):
        return group(
            [path([[-6, 3], [0, -4], [6, 3]], [[0, 0], [-4, 0], [0, 0]], [[0, 0], [4, 0], [0, 0]]), stroke(INK, 4.5)],
            shape_transform(position=(x, -100)),
        )

    return [arc(-12), arc(12)]


def closed_eyes():
    def line(x):
        return group(
            [path([[-6, 0], [6, 0]], [[0, 0], [-3, 3]], [[3, 3], [0, 0]]), stroke(INK, 4)],
            shape_transform(position=(x, -98)),
        )

    return [line(-12), line(12)]


def smile(width=8, depth=6):
    return group(
        [path([[-width, 0], [width, 0]], [[0, 0], [-width / 2, depth]], [[width / 2, depth], [0, 0]]), stroke(INK, 4)],
        shape_transform(position=(0, -80)),
    )


def shadow(scale):
    return shape_layer(
        "shadow",
        [group([ellipse((70, 10)), fill(LIME_950, 10)])],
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
    # Deux clignements, le second double, comme quelqu'un qui attend.
    blink = animated(
        [(0, [100, 100]), (70, [100, 100]), (74, [100, 10]), (78, [100, 100]),
         (196, [100, 100]), (200, [100, 10]), (204, [100, 100]), (210, [100, 10]), (214, [100, 100])]
    )
    # Le regard part à droite, revient, puis à gauche : elle observe autour d'elle.
    look = animated(
        [(0, [0, 0]), (100, [0, 0]), (108, [4, 0]), (140, [4, 0]), (150, [-4, 0]), (176, [-4, 0]), (186, [0, 0])],
        EASE_OUT,
    )
    layers = [rig(breath, float_y)]
    eyes = group(open_eyes(blink), shape_transform(position=look))
    layers += mascot_layers([eyes, smile(6, 5)], extras=[puffs(20), puffs(140)])
    layers.append(
        shadow(animated([(0, [100, 100]), (120, [94, 94]), (240, [100, 100])]))
    )
    return animation("mascot-idle", SIZE, SIZE, frames, layers)


def notebook(frames):
    """A small notebook held at the mascot's side; three lines get written, one after the other, then the page turns."""

    def line(y, width, t0):
        end = animated([(t0, 0), (t0 + 22, 100), (frames - 12, 100), (frames - 4, 0)], EASE_OUT)
        return group([path([[-12, y], [-12 + width, y]]), stroke(LIME_600, 3.5), trim(end)])

    page = group([rect((40, 48), radius=7), fill(WHITE)])
    edge = group([rect((40, 48), radius=7), stroke(INK, 3.5)])
    lines = [line(-12, 24, 6), line(-2, 18, 34), line(8, 22, 62)]
    return group([*lines, edge, page], shape_transform(position=(54, -58), rotation=8))


def pencil(frames):
    """Follows the lines being written: little back-and-forths, a lift between two lines."""
    xs = [(6, 44), (28, 66), (34, 44), (56, 60), (62, 44), (84, 64), (frames, 44)]
    keys = []
    for (t, x), y in zip(xs, [-70, -70, -60, -60, -50, -50, -70]):
        keys.append((t, [x, y]))
    position = animated([(0, [44, -70])] + keys)
    wiggle = animated([(t, -30 + (6 if i % 2 else -6)) for i, t in enumerate(range(0, frames + 1, 6))])
    body_ = group([rect((6, 26), (0, -13), radius=3), fill(ORANGE)])
    tip = group([path([[-3, 0], [3, 0], [0, 7]], closed=True), fill(INK)])
    return group([tip, body_], shape_transform(position=position, rotation=wiggle))


def mascot_writing():
    """Takes notes during a meeting: eyes on the notebook, the pencil writes, a blink now and then."""
    frames = 120
    breath = animated([(0, [100, 100]), (60, [102, 98]), (120, [100, 100])])
    blink = animated([(0, [100, 100]), (88, [100, 100]), (92, [100, 10]), (96, [100, 100])])
    eyes = group(open_eyes(blink), shape_transform(position=(5, 4)))
    layers = [rig(breath, list(FEET), rotation=4)]
    layers.insert(1, shape_layer("pencil", [pencil(frames)], transform(), index=4, parent=1))
    layers.insert(2, shape_layer("notebook", [notebook(frames)], transform(), index=6, parent=1))
    layers += mascot_layers([eyes, smile(4, 3)])
    layers.append(shadow(static([100, 100])))
    return animation("mascot-writing", SIZE, SIZE, frames, layers)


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
            (18, [94, 106]),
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
            (26, [FEET[0], FEET[1] - 16]),
            (42, list(FEET)),
        ]
    )
    layers = [rig(scale, jump, rotation=animated([(8, 0), (26, -6), (42, 0)]))]
    layers += mascot_layers([*happy_eyes(), smile(8, 9)], extras=[puffs(0)])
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
    position = animated([(delay, [x, -128]), (delay + 90, [x + 18, -150])])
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
    layers = [rig(breath, list(FEET), rotation=-8)]
    layers.insert(
        1,
        shape_layer(
            "z",
            [floating_z(54, 0, 7), floating_z(60, 80, 5), floating_z(50, 160, 6)],
            transform(),
            index=5,
            parent=1,
        ),
    )
    layers += mascot_layers([*closed_eyes(), smile(4, 2)])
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
    "mascot-writing": mascot_writing,
    "flame": flame,
    "confetti": confetti,
    "goal-check": goal_check,
}


if __name__ == "__main__":
    import icons

    os.makedirs(OUT, exist_ok=True)
    for name, build in ANIMATIONS.items():
        write(build(), os.path.join(OUT, f"{name}.json"))
        print(f"wrote {name}.json")
    built_icons = [build() for build in icons.ALL]
    for built in built_icons:
        write(built, os.path.join(OUT, f"{built['nm']}.json"))
        print(f"wrote {built['nm']}.json")

    import icon_paths

    web_icons = os.path.join(os.path.dirname(__file__), "..", "..", "..", "apps", "web", "src", "components", "icons.ts")
    with open(web_icons, "w", encoding="utf-8") as handle:
        handle.write(icon_paths.typescript(built_icons))
    print("wrote apps/web/src/components/icons.ts")
