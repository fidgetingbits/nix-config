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
MOON = (1480, 260)
FIRE = (960, 800)
FLAMES = 10  # Frames in the fire's loop
STAR_NAME = (270, 80, 290)  # Left, top and height of the name in the stars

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


### BACKGROUND ###


def pine(rng, x, base, height):
    """A pine tree as one outline: drooping branches down both sides."""
    tiers = rng.randint(7, 10)
    left, right = [], []
    for i in range(tiers):
        top = base - height * (1 - i / (tiers + 0.6))
        reach = height * 0.21 * ((i + 1) / tiers) ** 0.85
        tip = top + height * 0.15
        for side, sign in (left, -1), (right, 1):
            spread = reach * rng.uniform(0.85, 1.15)
            side.append((x + sign * spread, tip + rng.uniform(-3, 3)))
            side.append((x + sign * spread * 0.42, tip - height * 0.035))
    trunk = height * 0.018
    foot = [(x + trunk, base - height * 0.05), (x + trunk, base + 30)]
    foot += [(x - trunk, base + 30), (x - trunk, base - height * 0.05)]
    outline = path([(x, base - height), *right, *foot, *reversed(left)])
    return f'<path d="{outline}"/>'


def tree_line(rng, base, height, spacing, clearing=None):
    """Pines across the canvas, lower and further apart around a clearing."""
    trees = []
    x = -60
    while x < WIDTH + 60:
        tall = height * rng.uniform(0.7, 1.15)
        ground = base + rng.uniform(-8, 8)
        if clearing is None or abs(x - WIDTH / 2) > clearing:
            trees.append(pine(rng, x, ground, tall))
        x += spacing * rng.uniform(0.6, 1.3)
    return "".join(trees)


def background(settings, rng):
    night, blue = settings["night"], settings["blue"]
    moon, flame = settings["moon"], settings["flame"]
    defs = "".join(
        [
            gradient(
                "sky",
                [
                    (0, night, 1),
                    (0.45, mix(night, blue, 0.2), 1),
                    (0.75, mix(night, blue, 0.42), 1),
                ],
                "linearGradient",
                'x1="0" y1="0" x2="0" y2="1"',
            ),
            gradient(
                "halo", [(0, moon, 0.42), (0.3, moon, 0.15), (0.6, blue, 0.07), (1, blue, 0)]
            ),
            gradient("moon", [(0, "#ffffff", 1), (0.7, moon, 1), (1, mix(moon, blue, 0.18), 1)]),
            gradient(
                "ground",
                [(0, mix(night, blue, 0.16), 1), (1, mix(night, "#000000", 0.35), 1)],
                "linearGradient",
                'x1="0" y1="0" x2="0" y2="1"',
            ),
            gradient("warm", [(0, flame, 0.5), (0.4, flame, 0.2), (1, flame, 0)]),
            blur("mist", 26),
            blur("soft", 3),
        ]
    )
    body = [f"<defs>{defs}</defs>", f'<rect width="{WIDTH}" height="{HEIGHT}" fill="url(#sky)"/>']

    for _ in range(320):
        x, y = rng.uniform(0, WIDTH), rng.uniform(0, 640)
        size, shine = rng.choice([0.7, 0.9, 1.2, 1.6]), rng.uniform(0.2, 0.75) * (1 - y / 900)
        body.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{size}" fill="#fff" opacity="{shine:.2f}"/>')

    x, y = MOON
    body.append(f'<circle cx="{x}" cy="{y}" r="430" fill="url(#halo)"/>')
    body.append(f'<circle cx="{x}" cy="{y}" r="108" fill="url(#moon)"/>')
    crater = mix(moon, blue, 0.25)
    for dx, dy, r in (-38, -30, 24), (28, -48, 13), (36, 22, 29), (-22, 44, 17), (-62, 18, 10), (4, 0, 9):
        body.append(f'<circle cx="{x + dx}" cy="{y + dy}" r="{r}" fill="{crater}" opacity="0.4"/>')

    # Three rows of forest, darker towards the viewer, with mist in between
    rows = [(640, 210, 34, None, 0.27), (690, 300, 52, None, 0.17), (745, 400, 82, 430, 0.07)]
    for base, height, spacing, clearing, tint in rows:
        shade = mix(night, blue, tint)
        # Undergrowth, so the gaps between the trees get darker towards the ground
        fade = gradient(
            f"row{base}", [(0, shade, 0), (1, shade, 1)], "linearGradient", 'x1="0" y1="0" x2="0" y2="1"'
        )
        body.append(
            f'<defs>{fade}</defs><rect y="{base - height * 0.6}" width="{WIDTH}" '
            f'height="{height * 0.6 + 1}" fill="url(#row{base})"/>'
        )
        body.append(f'<g fill="{shade}">{tree_line(rng, base, height, spacing, clearing)}</g>')
        body.append(f'<rect y="{base}" width="{WIDTH}" height="{HEIGHT - base}" fill="{shade}"/>')
        body.append(
            f'<ellipse cx="{WIDTH / 2}" cy="{base + 5}" rx="1150" ry="26" '
            f'fill="{mix(blue, moon, 0.4)}" opacity="0.13" filter="url(#mist)"/>'
        )

    body.append(
        f'<path d="M0,735 Q480,690 960,702 T{WIDTH},730 V{HEIGHT} H0Z" fill="url(#ground)"/>'
    )
    x, y = FIRE
    body.append(f'<ellipse cx="{x}" cy="{y + 25}" rx="640" ry="205" fill="url(#warm)"/>')

    # Tufts of grass and small stones, lit where they are close to the fire
    for _ in range(420):
        gx, gy = rng.uniform(0, WIDTH), rng.uniform(745, 1070)
        near = max(0, 1 - math.hypot((gx - x) / 620, (gy - y) / 230))
        color = mix(mix(night, settings["green"], 0.16), flame, 0.45 * near)
        tall = rng.uniform(7, 15) * (0.5 + (gy - 700) / 400)
        blades = "".join(
            f"M{gx + d:.0f},{gy:.0f}q{d * 0.3:.1f},{-tall * 0.6:.1f} {d * 1.4:.1f},{-tall:.1f}"
            for d in (-4, 0, 4)
        )
        body.append(f'<path d="{blades}" stroke="{color}" stroke-width="1.6" fill="none"/>')
    for i in range(13):
        angle = 2 * math.pi * i / 13
        sx, sy = x + 88 * math.cos(angle), y + 8 + 27 * math.sin(angle)
        body.append(
            f'<ellipse cx="{sx:.0f}" cy="{sy:.0f}" rx="{rng.uniform(12, 17):.0f}" ry="9" '
            f'fill="{mix(mix(night, blue, 0.3), flame, 0.22)}"/>'
        )

    # Big trunks frame the clearing
    front = mix(night, "#000000", 0.5)
    body.append(f'<g fill="{front}">')
    for tx, tall in (-10, 1050), (165, 620), (1775, 720), (1935, 1090):
        body.append(pine(rng, tx, 1010, tall))
    body.append(f'<path d="M0,950 Q330,935 560,1080 H0Z M{WIDTH},950 Q1590,935 1360,1080 H{WIDTH}Z"/></g>')
    return svg(WIDTH, HEIGHT, "".join(body))


### FIRE ###


def fire(settings, frame):
    """One frame of the flames. Every wobble fits the loop a whole number of times."""
    turn = 2 * math.pi * frame / FLAMES
    layers = []
    shapes = [
        (settings["ember"], 62, 185, 0.0, 0.85),
        (settings["flame"], 47, 145, 1.3, 0.95),
        (mix(settings["flame"], settings["glow"], 0.75), 31, 100, 2.9, 1),
        (mix(settings["glow"], "#ffffff", 0.6), 16, 55, 4.1, 1),
    ]
    for color, half, tall, shift, opacity in shapes:
        tongues = []
        for offset, size in (-0.55, 0.62), (0.5, 0.7), (0, 1):
            wave = turn + shift + offset * 4
            peak = tall * size * (1 + 0.13 * math.sin(wave) + 0.06 * math.sin(2 * wave))
            lean = 13 * size * math.sin(wave + 1)
            cx, w = 120 + offset * half, half * (0.6 + 0.4 * size)
            tongues.append(
                f"M{cx - w:.1f},222 C{cx - w * 1.15:.1f},{222 - peak * 0.45:.1f} "
                f"{cx - w * 0.15 + lean * 0.3:.1f},{222 - peak * 0.55:.1f} {cx + lean:.1f},{222 - peak:.1f} "
                f"C{cx + w * 0.35 + lean * 0.4:.1f},{222 - peak * 0.6:.1f} "
                f"{cx + w * 1.15:.1f},{222 - peak * 0.4:.1f} {cx + w:.1f},222 "
                f"Q{cx:.1f},{222 + w * 0.45:.1f} {cx - w:.1f},222Z"
            )
        layers.append(f'<path d="{" ".join(tongues)}" fill="{color}" opacity="{opacity}"/>')
    bark, cut = mix("#5a3a28", settings["night"], 0.35), mix("#c9925e", settings["flame"], 0.3)
    logs = "".join(
        f'<g transform="rotate({angle} 120 236)"><rect x="42" y="227" width="156" height="20" rx="9" '
        f'fill="{bark}"/><ellipse cx="{end}" cy="237" rx="6" ry="9" fill="{cut}"/></g>'
        for angle, end in ((-13, 194), (13, 46))
    )
    return svg(240, 280, "".join(layers) + logs)


### GHOSTS ###


def ghost(settings, tone, view="front", lean=0, pose=None):
    """A small glowing ghost with a leaf on its head, on a 200x240 canvas.

    The ghosts around the fire have no arms here, because the script draws them
    between neighbours. The ones that count typed characters get a pose instead.
    """
    body_color = mix(settings["ghost"], "#ffffff", 0.32 - 0.16 * tone)
    edge = mix(settings["ghost"], settings["night"], 0.12 + 0.08 * tone)
    dark = mix(settings["night"], settings["green"], 0.15)
    defs = "".join(
        [
            gradient(
                "body",
                [(0, mix(body_color, "#ffffff", 0.6), 1), (0.55, body_color, 1), (1, edge, 1)],
                extra='cx="0.5" cy="0.36" r="0.72"',
            ),
            gradient("aura", [(0, settings["ghost"], 0.55), (0.55, settings["ghost"], 0.18), (1, settings["ghost"], 0)]),
        ]
    )
    shape = (
        "M52,196 C46,140 48,62 100,58 C152,62 154,140 148,196 "
        "Q140,210 131,198 Q121,186 111,199 Q100,212 89,199 Q79,186 69,198 Q60,210 52,196Z"
    )
    leaf = (
        f'<path d="M100,60 Q99,48 104,40" stroke="{settings["green"]}" stroke-width="4" fill="none"/>'
        f'<path d="M104,41 Q112,18 138,24 Q130,46 104,41Z" fill="{settings["green"]}"/>'
    )
    arms = ""
    lift = 0
    eyes = "open"
    if pose is not None:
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

    shift = {"front": 0, "left": -20, "right": 20, "back": None}[view]
    face = ""
    if shift is not None:
        for side in -1, 1:
            ex = 100 + shift + side * (17 if shift == 0 else 13)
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
            face += f'<ellipse cx="{blush}" cy="119" rx="8" ry="5" fill="{settings["ember"]}" opacity="0.3"/>'
        mouth = 100 + shift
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
    step = min(step, (MOON[0] - 260 - left) / (len(label) * 5.6))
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
    rng = random.Random(7)  # The same forest on every build

    def save(name, content):
        (svg_dir / f"{name}.svg").write_text(content)

    save("forest", background(settings, rng))
    for frame in range(FLAMES):
        save(f"fire{frame}", fire(settings, frame))
    for tone in range(3):
        for view in "front", "left", "right", "back":
            for lean, angle in enumerate((-9, 0, 9)):
                save(f"ghost-{view}-{tone}-{lean}", ghost(settings, tone, view, angle))
    for pose in range(8):
        save(f"typed{pose}", ghost(settings, pose % 3, pose=pose))

    hand = mix(settings["ghost"], "#ffffff", 0.24)
    save("arm", svg(24, 24, f'<circle cx="12" cy="12" r="10" fill="{hand}"/>'))
    for name, color, strength in (
        ("light", settings["flame"], 0.42),
        ("spark", settings["glow"], 1),
        ("shadow", "#000000", 0.5),
    ):
        fade = gradient("fade", [(0, color, strength), (0.4, color, strength * 0.4), (1, color, 0)])
        width, height = {"light": (900, 420), "spark": (16, 16), "shadow": (130, 36)}[name]
        shape = f'<ellipse cx="{width / 2}" cy="{height / 2}" rx="{width / 2}" ry="{height / 2}" fill="url(#fade)"/>'
        save(name, svg(width, height, f"<defs>{fade}</defs>{shape}"))

    stars, lines = constellation(settings["label"], rng)
    shine = gradient("fade", [(0, "#ffffff", 1), (0.22, "#ffffff", 0.9), (0.4, settings["moon"], 0.3), (1, settings["moon"], 0)])
    save(
        "star",
        svg(
            44,
            44,
            f'<defs>{shine}</defs><circle cx="22" cy="22" r="16" fill="url(#fade)"/>'
            '<path d="M22,1 L23.4,20.6 L43,22 L23.4,23.4 L22,43 L20.6,23.4 L1,22 L20.6,20.6Z" '
            'fill="#fff" opacity="0.8"/>',
        ),
    )
    strokes = "".join(
        f'<line x1="{a[0]:.1f}" y1="{a[1]:.1f}" x2="{b[0]:.1f}" y2="{b[1]:.1f}"/>' for a, b in lines
    )
    right = math.ceil(max((x for x, _ in stars), default=1)) + 20
    bottom = math.ceil(max((y for _, y in stars), default=1)) + 20
    save("lines", svg(right, bottom, f'<g stroke="{settings["moon"]}" stroke-width="2.2">{strokes}</g>'))

    tail = f'<defs>{gradient("tail", [(0, "#ffffff", 0), (1, "#ffffff", 0.95)], "linearGradient")}</defs>'
    save(
        "shooting",
        svg(180, 100, tail + '<path d="M2,2 L176,93 L172,98Z" fill="url(#tail)"/>'),
    )

    rows = []
    for index, (x, y) in enumerate(stars):
        rows.append(f"star[{index}].x = {x:.1f}; star[{index}].y = {y:.1f};")
    rows.append(f"star_count = {len(stars)};")

    values = {
        "STARS": "\n".join(rows),
        "BACKGROUND": ", ".join(f"{c / 255:.4f}" for c in rgb(settings["night"])),
        "TEXT": ", ".join(f"{c / 255:.4f}" for c in rgb(settings["moon"])),
        "FLAMES": str(FLAMES),
    }
    text = template.read_text()
    for name, value in values.items():
        text = text.replace(f"@{name}@", value)
    script.write_text(text)


main()
