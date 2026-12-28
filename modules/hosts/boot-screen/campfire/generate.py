"""Draw the campfire scene as SVGs and fill in its Plymouth script.

usage: generate.py <settings.json> <svg dir> <output script> <script template>

Everything is laid out on a 1920x1080 canvas, which the script scales to cover
the screen.
"""

import json
import math
import random
import sys
from pathlib import Path

WIDTH, HEIGHT = 1920, 1080
HORIZON = 700
MOON = (430, 420)
FIRE = (960, 800)
FLAMES = 10  # Frames in the fire's loop
STAR_NAME = (690, 85, 270)  # Left, top and height of the name in the stars

SKY = "#3c8096"
DEEP = "#173a4d"
INK = "#12303e"
CLOUD = "#c3dde2"
YELLOW = "#ffd95c"
ORANGE = "#f59a3c"
RED = "#e2552d"
GREEN = "#2f8a5b"
CREAM = "#fff6dc"
PAPER = "#fbfbf6"

CHARACTERS = "pale", "wanderer", "hedgehog", "mouse"

# Letters as strokes between stars. Each pair of digits is an x from 0 to 4 and
# a y from 0 (top) to 6 (bottom).
LETTERS = {
    "a": ["42 12 04 16 46", "42 46"],
    "b": ["00 06 36 44 32 02"],
    "c": ["43 22 04 26 45"],
    "d": ["40 46 16 04 12 42"],
    "e": ["04 44 32 12 04 16 46"],
    "f": ["40 21 26", "03 43"],
    "g": ["42 12 04 15 45", "42 46 18"],
    "h": ["00 06", "03 22 43 46"],
    "i": ["22 26", "20 20"],
    "j": ["32 37 18", "30 30"],
    "k": ["00 06", "42 04 46"],
    "l": ["10 15 36"],
    "m": ["06 02 13 26", "13 32 46"],
    "n": ["06 02", "03 22 43 46"],
    "o": ["22 04 26 44 22"],
    "p": ["08 02 32 44 36 06"],
    "q": ["48 42 12 04 16 46"],
    "r": ["06 02", "04 22 42"],
    "s": ["42 12 03 45 36 06"],
    "t": ["20 25 46", "02 42"],
    "u": ["02 05 26 45", "42 46"],
    "v": ["02 26 42"],
    "w": ["02 16 23 36 42"],
    "x": ["02 24 46", "42 24 06"],
    "y": ["02 25", "42 25 08"],
    "z": ["02 42 06 46"],
    "-": ["14 34"],
    "0": ["20 03 26 43 20"],
    "1": ["11 20 26"],
    "2": ["01 20 41 06 46"],
    "3": ["00 40 23 44 26 05"],
    "4": ["36 30 04 44"],
    "5": ["40 00 03 33 45 26 06"],
    "6": ["30 04 26 44 23 04"],
    "7": ["00 40 16"],
    "8": ["23 01 20 41 23 05 26 45 23"],
    "9": ["42 23 01 20 42 36"],
}


def rgb(color):
    return [int(color[i : i + 2], 16) for i in (1, 3, 5)]


def mix(a, b, amount):
    """Blend from a (0) to b (1)."""
    pairs = zip(rgb(a), rgb(b))
    return "#" + "".join(f"{round(x + (y - x) * amount):02x}" for x, y in pairs)


def svg(width, height, body):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}">{body}</svg>'
    )


def gradient(name, stops, kind="radialGradient", extra=""):
    inner = "".join(
        f'<stop offset="{offset}" stop-color="{color}" stop-opacity="{opacity}"/>'
        for offset, color, opacity in stops
    )
    return f'<{kind} id="{name}" {extra}>{inner}</{kind}>'


def blur(name, amount):
    return (
        f'<filter id="{name}" x="-50%" y="-50%" width="200%" height="200%">'
        f'<feGaussianBlur stdDeviation="{amount}"/></filter>'
    )


def path(points):
    return "M" + "L".join(f"{x:.1f},{y:.1f}" for x, y in points) + "Z"


def rough(name, amount, frequency=0.03):
    """A filter that makes edges look painted by hand."""
    return (
        f'<filter id="{name}" x="-10%" y="-10%" width="120%" height="120%">'
        f'<feTurbulence type="fractalNoise" baseFrequency="{frequency}" numOctaves="3" seed="4"/>'
        f'<feDisplacementMap in="SourceGraphic" scale="{amount}" '
        'xChannelSelector="R" yChannelSelector="G"/></filter>'
    )


### BACKGROUND ###


def cloud(rng, x, y, width, opacity):
    """A long flat cloud made of a few brush strokes."""
    strokes = []
    for i in range(5):
        length = width * rng.uniform(0.45, 1)
        left = x + rng.uniform(0, width - length)
        line = y + i * 13
        strokes.append(
            f'<path d="M{left:.0f},{line} q{length * 0.3:.0f},{-rng.uniform(12, 26):.0f} '
            f'{length * 0.6:.0f},-6 t{length * 0.4:.0f},10 q{-length * 0.4:.0f},16 {-length:.0f},-4Z"/>'
        )
    return f'<g fill="{CLOUD}" opacity="{opacity}" filter="url(#brush)">{"".join(strokes)}</g>'


def pointed_tree(rng, x, base, height, color):
    """A tall cone with brushed bark, and moonlight on the side of the moon."""
    half = height * rng.uniform(0.17, 0.23)
    lit = 1 if x < MOON[0] else -1
    glow = max(0.12, 1 - abs(x - MOON[0]) / 1100)
    tree = (
        f'<path d="M{x},{base - height} Q{x + half * 0.5:.0f},{base - height * 0.4:.0f} {x + half:.0f},{base} '
        f'H{x - half:.0f} Q{x - half * 0.5:.0f},{base - height * 0.4:.0f} {x},{base - height}Z" fill="{color}"/>'
    )
    tree += (
        f'<path d="M{x},{base - height} Q{x + lit * half * 0.5:.0f},{base - height * 0.4:.0f} '
        f'{x + lit * half * 0.8:.0f},{base - height * 0.2:.0f}" stroke="{YELLOW}" stroke-width="5" '
        f'stroke-linecap="round" fill="none" opacity="{glow:.2f}"/>'
    )
    strokes = ""
    for _ in range(9):
        down = rng.uniform(0.3, 0.92)
        sx = x + rng.uniform(-0.6, 0.6) * half * down
        sy = base - height * (1 - down)
        strokes += f"M{sx:.0f},{sy:.0f} l{(sx - x) * 0.12:.1f},{height * 0.07:.1f}"
    tree += f'<path d="{strokes}" stroke="{mix(color, CLOUD, 0.28)}" stroke-width="2.5" fill="none" opacity="0.7"/>'
    return tree


def round_tree(x, base, size, color):
    crown = "".join(
        f'<ellipse cx="{x + dx * size}" cy="{base - (1.05 + dy) * size}" rx="{0.46 * size}" ry="{0.36 * size}" fill="{color}"/>'
        for dx, dy in ((-0.35, 0), (0.35, 0.03), (0, 0.27))
    )
    branches = (
        f'<path d="M{x},{base} V{base - size * 0.9} M{x},{base - size * 0.45} l{-size * 0.32},{-size * 0.42} '
        f'M{x},{base - size * 0.5} l{size * 0.3},{-size * 0.4}" stroke="{INK}" stroke-width="{size * 0.075}" '
        'stroke-linecap="round" fill="none"/>'
    )
    return crown + branches


def tent(x, base):
    top = (x, base - 330)
    side, edge = GREEN, mix(GREEN, INK, 0.35)
    return (
        f'<path d="M{top[0]},{top[1]} L{x + 330},{base - 26} L{x + 95},{base + 28}Z" fill="{side}"/>'
        f'<path d="M{top[0]},{top[1]} L{x + 95},{base + 28} L{x - 150},{base}Z" fill="{INK}"/>'
        f'<path d="M{top[0]},{top[1]} Q{x - 40},{base - 130} {x - 150},{base} L{x - 105},{base + 5} '
        f'Q{x - 12},{base - 110} {top[0]},{top[1]}Z" fill="{edge}"/>'
        f'<path d="M{top[0]},{top[1]} Q{x + 22},{base - 130} {x + 45},{base + 17} L{x + 95},{base + 28}Z" fill="{edge}"/>'
        f'<path d="M{top[0]},{top[1]} L{x - 150},{base} M{top[0]},{top[1]} L{x + 95},{base + 28}" '
        f'stroke="{YELLOW}" stroke-width="6" stroke-linecap="round" fill="none"/>'
        f'<path d="M{x},{base - 370} V{base - 325} M{x + 330},{base - 56} V{base - 6} M{x + 95},{base - 8} V{base + 44}" '
        f'stroke="{CREAM}" stroke-width="6" stroke-linecap="round" fill="none"/>'
        f'<path d="M{x + 60},{base - 210} l38,95 M{x + 130},{base - 140} l58,72 M{x + 75},{base - 130} l30,85" '
        f'stroke="{mix(GREEN, INK, 0.3)}" stroke-width="4" stroke-linecap="round" fill="none"/>'
    )


def leaf(x, y, length, angle, color):
    return (
        f'<g transform="translate({x} {y}) rotate({angle})">'
        f'<path d="M0,0 Q{length * 0.24},{-length * 0.5} 0,{-length} Q{-length * 0.24},{-length * 0.5} 0,0Z" fill="{color}"/>'
        f'<path d="M0,0 V{-length * 0.9}" stroke="{mix(color, CLOUD, 0.45)}" stroke-width="3" fill="none"/></g>'
    )


def lantern_flower(x, y, size, base_y):
    """A bud that glows like a small lamp."""
    return (
        f'<path d="M{x},{y} Q{x - 10},{(y + base_y) / 2} {x - 45},{base_y}" stroke="#7d7440" stroke-width="5" fill="none"/>'
        f'<circle cx="{x}" cy="{y - size * 0.7}" r="{size * 1.9}" fill="url(#lamp)"/>'
        f'<ellipse cx="{x}" cy="{y}" rx="{size * 0.6}" ry="{size * 0.72}" fill="#4f9cab"/>'
        f'<path d="M{x - size * 0.55},{y - size * 0.2} L{x - size * 0.7},{y - size * 1.3} L{x - size * 0.25},{y - size * 0.85} '
        f"L{x},{y - size * 1.5} L{x + size * 0.25},{y - size * 0.85} L{x + size * 0.7},{y - size * 1.3} "
        f'L{x + size * 0.55},{y - size * 0.2} Q{x},{y + size * 0.2} {x - size * 0.55},{y - size * 0.2}Z" fill="{YELLOW}"/>'
    )


def background(rng):
    down = 'x1="0" y1="0" x2="0" y2="1"'
    defs = "".join(
        [
            gradient(
                "sky",
                [
                    (0, mix(SKY, DEEP, 0.55), 1),
                    (0.4, SKY, 1),
                    (0.68, mix(SKY, CLOUD, 0.38), 1),
                ],
                "linearGradient",
                down,
            ),
            gradient("halo", [(0, YELLOW, 0.6), (0.38, YELLOW, 0.3), (1, YELLOW, 0)]),
            gradient(
                "ground",
                [
                    (0, mix(SKY, DEEP, 0.45), 1),
                    (0.45, mix(SKY, CLOUD, 0.1), 1),
                    (1, DEEP, 1),
                ],
                "linearGradient",
                down,
            ),
            gradient("warm", [(0, YELLOW, 0.75), (0.3, ORANGE, 0.36), (1, ORANGE, 0)]),
            gradient("light", [(0, YELLOW, 0.26), (0.4, YELLOW, 0.1), (1, YELLOW, 0)]),
            gradient("lamp", [(0, YELLOW, 0.5), (1, YELLOW, 0)]),
            rough("brush", 22, 0.022),
            rough("edge", 9, 0.045),
            (
                '<filter id="paint" x="0" y="0" width="100%" height="100%">'
                '<feTurbulence type="fractalNoise" baseFrequency="0.004 0.09" numOctaves="4" seed="9"/>'
                '<feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0.9 0 0 0 -0.4"/></filter>'
            ),
        ]
    )
    body = [
        f"<defs>{defs}</defs>",
        f'<rect width="{WIDTH}" height="{HEIGHT}" fill="url(#sky)"/>',
    ]

    x, y = MOON
    body.append(f'<circle cx="{x}" cy="{y}" r="330" fill="url(#halo)"/>')
    body.append(
        f'<circle cx="{x + 14}" cy="{y + 8}" r="186" stroke="{CLOUD}" stroke-width="5" fill="none" '
        'opacity="0.55" filter="url(#edge)"/>'
    )
    body.append(
        f'<circle cx="{x}" cy="{y}" r="140" fill="{YELLOW}" filter="url(#edge)"/>'
    )
    body.append(
        f'<path d="M{x - 128},{y + 42} q130,-22 262,-4 q-20,24 -120,24 q-80,14 -128,2Z" '
        f'fill="{ORANGE}" opacity="0.32" filter="url(#edge)"/>'
    )
    body += [
        cloud(rng, 40, 285, 820, 0.62),
        cloud(rng, 330, 520, 640, 0.5),
        cloud(rng, 1330, 70, 700, 0.5),
        cloud(rng, 1130, 395, 480, 0.42),
        cloud(rng, -160, 90, 560, 0.35),
    ]

    # Small stars. The name later connects brighter ones, which the script draws
    for _ in range(90):
        sx, sy = rng.uniform(0, WIDTH), rng.uniform(0, 480)
        if math.hypot(sx - x, sy - y) > 230:
            body.append(
                f'<circle cx="{sx:.0f}" cy="{sy:.0f}" r="{rng.uniform(1, 2.2):.1f}" fill="{CREAM}" '
                f'opacity="{rng.uniform(0.35, 0.8):.2f}"/>'
            )

    for base, height, spacing, tint in (
        (HORIZON - 5, 150, 40, 0.42),
        (HORIZON + 25, 235, 74, 0.12),
    ):
        trees, tx = [], -20
        while tx < WIDTH + 40:
            color = mix(INK, mix(SKY, "#6a7898", 0.4), tint + rng.uniform(-0.05, 0.14))
            trees.append(
                pointed_tree(rng, int(tx), base, height * rng.uniform(0.6, 1.2), color)
            )
            tx += spacing * rng.uniform(0.6, 1.35)
        body.append(f'<g filter="url(#edge)">{"".join(trees)}</g>')
    body.append(
        '<g filter="url(#edge)">'
        + round_tree(1105, HORIZON + 32, 145, "#2c6f73")
        + round_tree(560, HORIZON + 34, 120, "#6d93a6")
        + round_tree(1765, HORIZON + 45, 175, "#517f95")
        + "</g>"
    )

    body.append(
        f'<path d="M0,{HORIZON + 22} Q500,{HORIZON - 12} 960,{HORIZON + 8} T{WIDTH},{HORIZON + 26} V{HEIGHT + 40} H0Z" '
        'fill="url(#ground)" filter="url(#edge)"/>'
    )
    fx, fy = FIRE
    body.append(
        f'<ellipse cx="{fx}" cy="{fy + 20}" rx="620" ry="190" fill="url(#warm)"/>'
    )
    dashes = ""
    for _ in range(46):
        angle, far = rng.uniform(0, 2 * math.pi), rng.uniform(0.3, 1)
        dx, dy = fx + 480 * far * math.cos(angle), fy + 25 + 130 * far * math.sin(angle)
        dashes += f"M{dx:.0f},{dy:.0f} q{rng.uniform(30, 60):.0f},-3 {rng.uniform(70, 130):.0f},{rng.uniform(-3, 3):.0f}"
    body.append(
        f'<path d="{dashes}" stroke="{YELLOW}" stroke-width="3" stroke-linecap="round" fill="none" '
        'opacity="0.5" filter="url(#edge)"/>'
    )
    body.append(f'<g filter="url(#edge)">{tent(1490, 790)}</g>')

    flowers = ""
    for tx, ty, size in (
        (1290, 800, 30),
        (1335, 775, 24),
        (1690, 835, 32),
        (1745, 800, 26),
        (1640, 862, 24),
        (195, 800, 24),
    ):
        flowers += (
            f'<path d="M{tx},{ty} v{size * 1.8}" stroke="{INK}" stroke-width="4"/>'
        )
        flowers += "".join(
            leaf(tx, ty + 4, size * 1.35, angle, RED) for angle in (-62, -28, 5, 38, 68)
        )
    body.append(f'<g filter="url(#edge)">{flowers}</g>')

    for i in range(13):
        angle = 2 * math.pi * i / 13
        sx, sy = fx + 90 * math.cos(angle), fy + 10 + 27 * math.sin(angle)
        body.append(
            f'<ellipse cx="{sx:.0f}" cy="{sy:.0f}" rx="{rng.uniform(12, 17):.0f}" ry="9" fill="{mix(INK, SKY, 0.35)}"/>'
        )

    body.append(
        f'<ellipse cx="{fx}" cy="{fy + 10}" rx="450" ry="210" fill="url(#light)"/>'
    )

    # Hills and big plants in front
    front = [
        f'<path d="M1240,1080 Q1560,985 1940,885 V1120 H1240Z" fill="{mix(SKY, INK, 0.62)}"/>',
        f'<path d="M-20,960 Q330,985 640,1080 V1120 H-20Z" fill="{mix(SKY, INK, 0.72)}"/>',
    ]
    for lx, ly, length, angle, tint in (
        (30, 1090, 300, -28, 0.5),
        (110, 1100, 330, 4, 0.35),
        (230, 1100, 290, 30, 0.55),
        (20, 1000, 230, -8, 0.25),
        (170, 1010, 210, 46, 0.4),
        (330, 1100, 230, 48, 0.3),
        (90, 960, 170, 26, 0.3),
        (400, 1110, 180, 14, 0.6),
    ):
        front.append(leaf(lx, ly, length, angle, mix("#4f9099", DEEP, tint)))
    front += [
        lantern_flower(255, 790, 40, 1000),
        lantern_flower(345, 880, 36, 1050),
        lantern_flower(75, 740, 34, 960),
    ]
    blades = "".join(
        f"M{gx},{gy} q{lean * 0.2},{-tall * 0.6} {lean},{-tall}"
        for gx, gy, lean, tall in (
            (1500, 1010, -22, 95),
            (1515, 1010, -4, 130),
            (1530, 1008, 16, 110),
            (1545, 1006, 30, 80),
            (1770, 960, -16, 90),
            (1784, 958, 4, 120),
            (1800, 955, 20, 85),
            (1230, 960, -14, 50),
            (1242, 960, 3, 72),
            (1254, 960, 18, 48),
        )
    )
    front.append(
        f'<path d="{blades}" stroke="{CLOUD}" stroke-width="5" stroke-linecap="round" fill="none" opacity="0.75"/>'
    )
    body.append(f'<g filter="url(#edge)">{"".join(front)}</g>')

    # Brush marks over everything
    body.append(
        f'<rect width="{WIDTH}" height="{HEIGHT}" filter="url(#paint)" opacity="0.13"/>'
    )
    return svg(WIDTH, HEIGHT, "".join(body))


def rocks():
    """The stones that the ghosts hide behind, on a 460x150 canvas."""
    stones = "".join(
        f'<path d="M{x - w},160 Q{x - w * 1.05},{150 - h} {x - w * 0.1},{150 - h} Q{x + w * 1.1},{150 - h * 0.95} {x + w},160Z" '
        f'fill="{mix("#7d98a3", INK, tint)}" stroke="{INK}" stroke-width="4"/>'
        f'<path d="M{x - w * 0.55},{150 - h * 0.72} q{w * 0.35},{-h * 0.16} {w * 0.7},{-h * 0.06}" '
        f'stroke="{CLOUD}" stroke-width="4" stroke-linecap="round" fill="none" opacity="0.6"/>'
        for x, w, h, tint in (
            (90, 78, 74, 0.3),
            (365, 86, 82, 0.35),
            (225, 98, 112, 0.2),
            (140, 56, 46, 0.1),
            (300, 60, 50, 0.12),
        )
    )
    return svg(460, 150, stones)


### FIRE ###


def fire(frame):
    """One frame of the flames. Every wobble fits the loop a whole number of times."""
    turn = 2 * math.pi * frame / FLAMES
    layers = []
    shapes = [
        (ORANGE, 74, 185, 9, 0.0, 0.9),
        (YELLOW, 60, 155, 8, 1.3, 1),
        (mix(YELLOW, CREAM, 0.75), 40, 112, 6, 2.9, 1),
    ]
    for color, half, tall, count, shift, opacity in shapes:
        blades = ""
        for i in range(count):
            side = 2 * i / (count - 1) - 1
            wave = turn * (1 + i % 2) + shift + i * 1.9
            peak = tall * (1 - 0.62 * side * side) * (1 + 0.14 * math.sin(wave))
            tip = 120 + side * half * 1.35 + 9 * math.sin(wave + 1)
            foot, w = 120 + side * half * 0.55, half * 0.3
            blades += (
                f"M{foot - w:.1f},226 Q{foot - w * 1.3 + side * half * 0.4:.1f},{226 - peak * 0.5:.1f} {tip:.1f},{226 - peak:.1f} "
                f"Q{foot + w * 1.3 + side * half * 0.4:.1f},{226 - peak * 0.5:.1f} {foot + w:.1f},226Z "
            )
        layers.append(f'<path d="{blades}" fill="{color}" opacity="{opacity}"/>')
    logs = "".join(
        f'<g transform="rotate({angle} 120 236)"><rect x="42" y="227" width="156" height="20" rx="9" '
        f'fill="#4b3327" stroke="{INK}" stroke-width="3"/><ellipse cx="{end}" cy="237" rx="6" ry="9" fill="{ORANGE}"/></g>'
        for angle, end in ((-13, 194), (13, 46))
    )
    return svg(240, 280, "".join(layers) + logs)


### CHARACTERS ###

LINE = (
    f'stroke="{INK}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"'
)


def eyes(x, y, apart, size=5):
    return "".join(
        f'<ellipse cx="{x + side * apart}" cy="{y}" rx="{size}" ry="{size * 1.3}" fill="{INK}"/>'
        f'<circle cx="{x + side * apart + 1.5}" cy="{y - 2.5}" r="1.8" fill="#fff"/>'
        for side in (-1, 1)
    )


def limbs(color, shoulder, width, up, thick=15):
    """Both arms, hanging down or thrown up for the dance."""
    drawn = ""
    for side in -1, 1:
        x = 120 + side * width
        end = (side * 34, -44) if up else (side * 13, 42)
        bend = (side * 30, -4) if up else (side * 17, 16)
        arm = f"M{x},{shoulder} q{bend[0]},{bend[1]} {end[0]},{end[1]}"
        for stroke, extra in (INK, 8), (color, 0):
            drawn += f'<path d="{arm}" stroke="{stroke}" stroke-width="{thick + extra}" stroke-linecap="round" fill="none"/>'
    return drawn


def pale(shift, up):
    """Round and white, with long soft ears and a yellow scarf."""
    turned = shift is None
    look = 120 + (shift or 0)
    drawn = f'<path d="M98,240 v12 h-14 M142,240 v12 h14" fill="none" {LINE}/>'
    drawn += limbs(PAPER, 160, 44, up)
    for side in -1, 1:
        ear = look * 0.5 + 60 + side * 27
        drawn += (
            f'<path d="M{ear},58 q{side * 12},-42 {side * 30},-26 q{side * 14},24 {side * 4},66 q{side * -14},2 {side * -22},-24Z" '
            f'fill="{PAPER}" {LINE}/>'
        )
    drawn += f'<path d="M120,118 C172,118 184,246 146,246 H94 C56,246 68,118 120,118Z" fill="{PAPER}" {LINE}/>'
    drawn += f'<ellipse cx="{(look + 120) / 2}" cy="88" rx="50" ry="45" fill="{PAPER}" {LINE}/>'
    drawn += f'<path d="M80,124 Q120,146 160,124 L163,139 Q120,162 77,139Z" fill="{YELLOW}" {LINE}/>'
    if turned:
        return drawn + f'<circle cx="120" cy="222" r="15" fill="{PAPER}" {LINE}/>'
    drawn += eyes(look, 82, 17)
    drawn += f'<path d="M{look - 6},96 h12 l-6,7Z" fill="#e58f86" stroke="{INK}" stroke-width="3" stroke-linejoin="round"/>'
    drawn += f'<path d="M{look - 11},108 q11,9 22,0" fill="none" stroke="{INK}" stroke-width="3.5" stroke-linecap="round"/>'
    return drawn


def wanderer(shift, up):
    """A traveller in a green hooded cloak, with an orange scarf and a feather."""
    look = 120 + (shift or 0)
    cloak, shade = "#3d9b62", "#2c7a4c"
    drawn = f'<path d="M100,236 v14 h-16 M140,236 v14 h16" fill="none" stroke="{INK}" stroke-width="13" stroke-linejoin="round"/>'
    drawn += limbs(cloak, 150, 36, up, 17)
    drawn += f'<path d="M120,104 C160,110 176,190 180,236 Q120,254 60,236 C64,190 80,110 120,104Z" fill="{cloak}" {LINE}/>'
    drawn += f'<path d="M92,176 q-6,34 -8,60 M150,184 q6,28 6,54" fill="none" stroke="{shade}" stroke-width="5" stroke-linecap="round"/>'
    hood = (look + 120) / 2
    drawn += (
        f'<path d="M{hood + 24},50 q34,-38 48,-28 q-4,24 -40,42Z" fill="{CREAM}" stroke="{INK}" stroke-width="4" stroke-linejoin="round"/>'
        f'<path d="M{hood},36 C{hood + 58},36 {hood + 62},118 {hood + 40},130 H{hood - 40} C{hood - 62},118 {hood - 58},36 {hood},36Z" '
        f'fill="{cloak}" {LINE}/>'
    )
    if shift is None:
        drawn += f'<path d="M120,42 v80" stroke="{shade}" stroke-width="5" stroke-linecap="round"/>'
    else:
        drawn += f'<ellipse cx="{look}" cy="90" rx="34" ry="33" fill="#f8d9b8" {LINE}/>'
        drawn += f'<path d="M{look - 32},80 q16,-32 40,-20 q18,2 24,20 q-20,-10 -32,-10 q-14,12 -32,10Z" fill="#a8642e"/>'
        drawn += eyes(look, 92, 13)
        drawn += f'<path d="M{look - 9},107 q9,8 18,0" fill="none" stroke="{INK}" stroke-width="3.5" stroke-linecap="round"/>'
        drawn += f'<path d="M{look - 25},101 h7 M{look + 18},101 h7" stroke="{RED}" stroke-width="5" stroke-linecap="round" opacity="0.5"/>'
    drawn += f'<path d="M80,124 Q120,142 160,124 L160,139 Q120,157 80,139Z" fill="{ORANGE}" {LINE}/>'
    return (
        drawn + f'<path d="M146,142 l14,40 l-20,-3 l-8,-34Z" fill="{ORANGE}" {LINE}/>'
    )


def hedgehog(shift, up):
    """Dark and prickly, with a striped scarf."""
    look = 120 + (shift or 0)
    spikes = []
    for i in range(34):
        angle = 2 * math.pi * i / 34 + math.pi / 2
        reach = 1 if i % 2 else 0.84
        spikes.append(
            f"{120 + 74 * reach * math.cos(angle):.0f},{168 + 80 * reach * math.sin(angle):.0f}"
        )
    drawn = f'<path d="M100,238 v13 h-14 M140,238 v13 h14" fill="none" {LINE}/>'
    drawn += limbs("#d9b48c", 178, 52, up, 11)
    drawn += f'<polygon points="{" ".join(spikes)}" fill="#54434a" {LINE}/>'
    if shift is None:
        ticks = "".join(
            f"M{x},{y} l0,13"
            for x, y in (
                (92, 130),
                (120, 120),
                (148, 130),
                (80, 165),
                (108, 158),
                (136, 158),
                (162, 165),
                (96, 195),
                (124, 192),
                (150, 197),
            )
        )
        return (
            drawn
            + f'<path d="{ticks}" stroke="#8d7278" stroke-width="5" stroke-linecap="round"/>'
        )
    drawn += f'<path d="M{look},126 C{look + 48},126 {look + 46},214 {look},214 C{look - 46},214 {look - 48},126 {look},126Z" fill="#ecc9a0" {LINE}/>'
    drawn += eyes(look, 158, 15)
    drawn += f'<ellipse cx="{look + (shift or 0) * 0.3}" cy="174" rx="8" ry="6" fill="{INK}"/>'
    drawn += f'<path d="M{look - 9},186 q9,8 18,0" fill="none" stroke="{INK}" stroke-width="3.5" stroke-linecap="round"/>'
    scarf = "M82,206 Q120,226 158,206 L160,221 Q120,242 80,221Z"
    drawn += f'<path d="{scarf}" fill="#4aa3c4" {LINE}/>'
    return (
        drawn
        + f'<path d="M100,215 l-2,14 M120,219 v15 M140,215 l2,14" stroke="{CREAM}" stroke-width="5"/>'
    )


def mouse(shift, up):
    """Small, with big round ears and a dotted red dress."""
    look = 120 + (shift or 0) * 0.8
    fur = "#b9b4b0"
    drawn = f'<path d="M108,234 v16 h-11 M132,234 v16 h11" fill="none" {LINE}/>'
    if shift is None:
        drawn += f'<path d="M136,226 q44,8 36,-32" fill="none" {LINE}/>'
    drawn += limbs(fur, 184, 24, up, 9)
    drawn += f'<path d="M106,162 H134 L160,234 Q120,246 80,234Z" fill="{RED}" {LINE}/>'
    drawn += "".join(
        f'<circle cx="{x}" cy="{y}" r="4" fill="{CREAM}"/>'
        for x, y in ((112, 190), (130, 196), (102, 216), (122, 220), (142, 218))
    )
    for side in -1, 1:
        ear = (look + 120) / 2 + side * 33
        drawn += f'<circle cx="{ear}" cy="110" r="23" fill="{fur}" {LINE}/>'
        if shift is not None:
            drawn += f'<circle cx="{ear}" cy="112" r="12" fill="#eba9a0"/>'
    drawn += f'<ellipse cx="{(look + 120) / 2}" cy="143" rx="37" ry="31" fill="{fur}" {LINE}/>'
    if shift is None:
        return drawn
    drawn += eyes(look, 140, 13, 4.5)
    drawn += f'<circle cx="{look}" cy="152" r="5" fill="{RED}"/>'
    return (
        drawn
        + f'<path d="M{look - 7},160 q7,6 14,0" fill="none" stroke="{INK}" stroke-width="3" stroke-linecap="round"/>'
    )


def character(name, view, pose, picture=None):
    """One character on a 300x320 canvas. In poses 0 and 2 it dances to one side."""
    shift = {"front": 0, "left": -12, "right": 12, "back": None}[view]
    angle = (-9, 0, 9)[pose]
    if picture:
        # Pictures should look to the right, and get mirrored to look left
        mirror = "translate(240 0) scale(-1 1)" if view == "left" else ""
        inner = (
            f'<image href="{picture}" x="0" y="6" width="240" height="248" '
            f'preserveAspectRatio="xMidYMax meet" transform="{mirror}"/>'
        )
    else:
        inner = globals()[name](shift, pose != 1)
    return svg(
        300, 320, f'<g transform="translate(30 52) rotate({angle} 120 250)">{inner}</g>'
    )


### GHOSTS ###


def ghost(tone=0, pose=None):
    """A small glowing ghost with a leaf on its head, on a 200x240 canvas.

    The ones at the back have small arms, and the ones that count typed
    characters each get a pose.
    """
    body_color = mix(PAPER, "#a8d8d8", 0.1 + 0.14 * tone)
    edge = mix(PAPER, SKY, 0.3 + 0.1 * tone)
    dark = INK
    lean = 0
    defs = "".join(
        [
            gradient(
                "body",
                [
                    (0, mix(body_color, "#ffffff", 0.6), 1),
                    (0.55, body_color, 1),
                    (1, edge, 1),
                ],
                extra='cx="0.5" cy="0.36" r="0.72"',
            ),
            gradient("aura", [(0, PAPER, 0.4), (0.55, PAPER, 0.12), (1, PAPER, 0)]),
        ]
    )
    shape = (
        "M52,196 C46,140 48,62 100,58 C152,62 154,140 148,196 "
        "Q140,210 131,198 Q121,186 111,199 Q100,212 89,199 Q79,186 69,198 Q60,210 52,196Z"
    )
    leaf = (
        f'<path d="M100,60 Q99,48 104,40" stroke="{GREEN}" stroke-width="4" fill="none"/>'
        f'<path d="M104,41 Q112,18 138,24 Q130,46 104,41Z" fill="{GREEN}"/>'
    )
    arms = f'<path d="M62,120 q-20,-4 -26,-22 M138,120 q20,-4 26,-22" stroke="{body_color}" stroke-width="13" stroke-linecap="round" fill="none"/>'
    lift = 0
    eyes = "open"
    if pose is not None:
        arms = ""
        # Where the hands go, how the ghost leans, how high it jumps and its eyes
        left, right, lean, lift, eyes = [
            ((26, 70), (174, 70), 0, 0, "open"),
            ((30, 150), (178, 66), 7, 0, "happy"),
            ((22, 118), (178, 118), 0, 18, "happy"),
            ((30, 160), (170, 160), -14, 0, "asleep"),
            ((22, 66), (170, 150), -9, 6, "open"),
            ((84, 128), (116, 128), 0, 0, "happy"),
            ((22, 96), (176, 140), 13, 12, "open"),
            ((34, 158), (166, 158), 0, -10, "wide"),
        ][pose]
        for (hx, hy), sx in (left, 62), (right, 138):
            arms += (
                f'<path d="M{sx},122 Q{(sx + hx) / 2:.0f},{(122 + hy) / 2 + 12:.0f} {hx},{hy}" '
                f'stroke="{body_color}" stroke-width="17" stroke-linecap="round" fill="none"/>'
            )

    face = ""
    for side in -1, 1:
        ex = 100 + side * 17
        if eyes in ("open", "wide"):
            size = 6 if eyes == "open" else 8
            face += f'<ellipse cx="{ex}" cy="104" rx="{size}" ry="{size * 1.35}" fill="{dark}"/>'
            face += f'<circle cx="{ex + 2}" cy="101" r="2.2" fill="#fff"/>'
        else:
            bend = -9 if eyes == "happy" else 8
            face += (
                f'<path d="M{ex - 8},105 q8,{bend} 16,0" stroke="{dark}" stroke-width="4" '
                'stroke-linecap="round" fill="none"/>'
            )
        blush = ex + side * 11
        face += (
            f'<ellipse cx="{blush}" cy="119" rx="8" ry="5" fill="{RED}" opacity="0.3"/>'
        )
    mouth = 100
    if eyes == "wide":
        face += f'<ellipse cx="{mouth}" cy="124" rx="5" ry="7" fill="{dark}"/>'
    else:
        face += (
            f'<path d="M{mouth - 8},119 q8,9 16,0" stroke="{dark}" stroke-width="3.5" '
            'stroke-linecap="round" fill="none"/>'
        )
    return svg(
        200,
        240,
        f'<defs>{defs}</defs><ellipse cx="100" cy="128" rx="100" ry="112" fill="url(#aura)"/>'
        f'<g transform="translate(0 {-lift}) rotate({lean} 100 200)">{leaf}{arms}'
        f'<path d="{shape}" fill="url(#body)"/>{face}</g>',
    )


### NAME IN THE STARS ###


def constellation(label, rng):
    """The label as star positions and the lines between them, as canvas pixels."""
    left, top, height = STAR_NAME
    step = height / 8
    # Keep long names clear of the moon
    step = min(step, (WIDTH - 70 - left) / (len(label) * 5.6))
    stars, lines = {}, []
    for index, letter in enumerate(label.lower()):
        for stroke in LETTERS.get(letter, []):
            previous = None
            for x, y in (map(int, point) for point in stroke.split()):
                key = (index, x, y)
                if key not in stars:
                    stars[key] = (
                        left + (index * 5.6 + x) * step + rng.uniform(-3, 3),
                        top + y * step + rng.uniform(-3, 3),
                    )
                if previous is not None and previous != key:
                    lines.append((stars[previous], stars[key]))
                previous = key
    return list(stars.values()), lines


def main():
    settings_file, svg_dir, script, template = map(Path, sys.argv[1:])
    settings = json.loads(settings_file.read_text())
    rng = random.Random(7)  # The same scene on every build

    def save(name, content):
        (svg_dir / f"{name}.svg").write_text(content)

    save("background", background(rng))
    save("rocks", rocks())
    for frame in range(FLAMES):
        save(f"fire{frame}", fire(frame))
    for index, name in enumerate(CHARACTERS):
        for view in "front", "left", "right", "back":
            for pose in range(3):
                picture = settings["pictures"].get(name)
                save(
                    f"character{index}-{view}-{pose}",
                    character(name, view, pose, picture),
                )
    for tone in range(3):
        save(f"ghost{tone}", ghost(tone))
    for pose in range(8):
        save(f"typed{pose}", ghost(pose % 3, pose))

    for name, color, strength in (
        ("light", YELLOW, 0.5),
        ("spark", YELLOW, 1),
        ("shadow", INK, 0.6),
    ):
        fade = gradient(
            "fade", [(0, color, strength), (0.4, color, strength * 0.4), (1, color, 0)]
        )
        width, height = {"light": (420, 200), "spark": (16, 16), "shadow": (130, 36)}[
            name
        ]
        shape = f'<ellipse cx="{width / 2}" cy="{height / 2}" rx="{width / 2}" ry="{height / 2}" fill="url(#fade)"/>'
        save(name, svg(width, height, f"<defs>{fade}</defs>{shape}"))

    # The stars of the name look like any other, until the lines appear
    stars, lines = constellation(settings["label"], rng)
    named = len(stars)
    while len(stars) < named + 22:
        x, y = rng.uniform(40, WIDTH - 40), rng.uniform(30, 440)
        if math.hypot(x - MOON[0], y - MOON[1]) > 240 and all(
            math.hypot(x - a, y - b) > 60 for a, b in stars
        ):
            stars.append((x, y))
    rng.shuffle(stars)
    points = " ".join(
        f"{22 + r * math.sin(math.pi * i / 5):.1f},{22 - r * math.cos(math.pi * i / 5):.1f}"
        for i, r in enumerate([17, 7] * 5)
    )
    glow = gradient("fade", [(0, YELLOW, 0.45), (1, YELLOW, 0)])
    save(
        "star",
        svg(
            44,
            44,
            f'<defs>{glow}</defs><circle cx="22" cy="22" r="22" fill="url(#fade)"/>'
            f'<polygon points="{points}" fill="{mix(YELLOW, CREAM, 0.45)}"/>',
        ),
    )

    rows = []
    for index, (x, y) in enumerate(stars):
        rows.append(f"star[{index}].x = {x:.1f}; star[{index}].y = {y:.1f};")
    for index, (a, b) in enumerate(lines):
        left, top = min(a[0], b[0]) - 6, min(a[1], b[1]) - 6
        width, height = abs(a[0] - b[0]) + 12, abs(a[1] - b[1]) + 12
        stroke = (
            f'<line x1="{a[0] - left:.1f}" y1="{a[1] - top:.1f}" x2="{b[0] - left:.1f}" y2="{b[1] - top:.1f}" '
            f'stroke="{mix(YELLOW, CREAM, 0.5)}" stroke-width="5" stroke-linecap="round"/>'
        )
        save(f"line{index}", svg(math.ceil(width), math.ceil(height), stroke))
        rows.append(
            f"line[{index}].x = {left + width / 2:.1f}; line[{index}].y = {top + height / 2:.1f};"
        )
    rows += [f"star_count = {len(stars)};", f"line_count = {len(lines)};"]

    tail = f"<defs>{gradient('tail', [(0, YELLOW, 0), (1, CREAM, 0.95)], 'linearGradient')}</defs>"
    save(
        "shooting",
        svg(180, 100, tail + '<path d="M2,2 L176,91 L170,98Z" fill="url(#tail)"/>'),
    )

    values = {
        "STARS": "\n".join(rows),
        "BACKGROUND": ", ".join(f"{c / 255:.4f}" for c in rgb(SKY)),
        "TEXT": ", ".join(f"{c / 255:.4f}" for c in rgb(CREAM)),
        "ZOOM": str(settings["zoom"]),
        "FLAMES": str(FLAMES),
        "CHARACTERS": str(len(CHARACTERS)),
    }
    text = template.read_text()
    for name, value in values.items():
        text = text.replace(f"@{name}@", value)
    script.write_text(text)


main()
