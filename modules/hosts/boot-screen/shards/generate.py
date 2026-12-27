"""Draw the gem's facets as SVGs and fill in the Plymouth script.

usage: generate.py <settings.json> <svg dir> <output script> <script template>
"""

import json
import math
import sys
from pathlib import Path

SIZE = 1000  # Gem canvas in pixels; the script scales it to the screen
SIDES = 8


def rgb(color):
    return [int(color[i : i + 2], 16) for i in (1, 3, 5)]


def mix(a, b, amount):
    """Blend from a (0) to b (1)."""
    pairs = zip(rgb(a), rgb(b))
    return "#" + "".join(f"{round(x + (y - x) * amount):02x}" for x, y in pairs)


def ring(radius, offset, squash=1.0):
    angles = [2 * math.pi * (i + offset) / SIDES for i in range(SIDES)]
    return [
        (SIZE / 2 + radius * math.cos(a), SIZE / 2 + radius * squash * math.sin(a))
        for a in angles
    ]


def facets():
    """An octagonal cut seen from above: a rim, a middle ring and a table."""
    outer = ring(480, 0.5)
    middle = ring(330, 0)
    table = ring(190, 0.5)
    for i in range(SIDES):
        after = (i + 1) % SIDES
        yield [outer[i], outer[after], middle[after]]
        yield [outer[i], middle[after], middle[i]]
        yield [middle[i], middle[after], table[i]]
        yield [middle[after], table[after], table[i]]
    yield table


def svg(width, height, body):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}">'
        f"{body}</svg>"
    )


def main():
    settings_file, svg_dir, script, template = map(Path, sys.argv[1:])
    settings = json.loads(settings_file.read_text())
    accents = settings["accents"]
    lines = []

    for index, points in enumerate(facets()):
        xs, ys = zip(*points)
        left, top = math.floor(min(xs)) - 2, math.floor(min(ys)) - 2
        width, height = math.ceil(max(xs)) + 2 - left, math.ceil(max(ys)) + 2 - top
        cx, cy = sum(xs) / len(xs) - SIZE / 2, sum(ys) / len(ys) - SIZE / 2
        angle = math.atan2(cy, cx)

        # Accents run around the gem, and the light comes from the top left
        turn = (angle / (2 * math.pi)) % 1 * len(accents)
        base = mix(
            accents[int(turn) % len(accents)],
            accents[(int(turn) + 1) % len(accents)],
            turn % 1,
        )
        light = math.cos(angle + 3 * math.pi / 4) * min(1, math.hypot(cx, cy) / 200)
        light += 0.25 * (-1) ** index
        if light > 0:
            fill = mix(base, settings["shine"], min(0.55, light * 0.45))
        else:
            fill = mix(base, settings["shade"], min(0.55, -light * 0.45))

        outline = " ".join(f"{x - left:.1f},{y - top:.1f}" for x, y in points)
        for name, color in ("facet", fill), ("glint", settings["shine"]):
            shape = (
                f'<polygon points="{outline}" fill="{color}" stroke="{color}" '
                'stroke-width="1.5" stroke-linejoin="round"/>'
            )
            (svg_dir / f"{name}{index}.svg").write_text(svg(width, height, shape))

        # Loose shards leave along their own direction, some further than others
        reach = 0.75 + 0.5 * ((index * 7) % 5) / 4
        values = {
            "left": left - SIZE / 2,
            "top": top - SIZE / 2,
            "dx": math.cos(angle) * reach if index < 4 * SIDES else 0,
            "dy": math.sin(angle) * reach if index < 4 * SIDES else 0,
            "phase": (index * 2.4) % (2 * math.pi),
            "sweep": (cx + cy) / SIZE,
        }
        lines += [f"facet[{index}].{k} = {v:.4f};" for k, v in values.items()]
    lines.append(f"facet_count = {index + 1};")

    diamond = '<polygon points="20,2 38,20 20,38 2,20" fill="{}"/>'
    (svg_dir / "bullet.svg").write_text(svg(40, 40, diamond.format(accents[0])))
    (svg_dir / "spark.svg").write_text(svg(40, 40, diamond.format(accents[1])))
    label = (
        f'<text x="600" y="110" text-anchor="middle" font-size="90" letter-spacing="28" '
        f'font-family="{settings["font"]}" fill="{settings["text"]}">'
        f"{settings['label']}</text>"
    )
    (svg_dir / "label.svg").write_text(svg(1200, 150, label))

    text = template.read_text()
    text = text.replace("@FACETS@", "\n".join(lines))
    for name in "background", "text":
        text = text.replace(
            f"@{name.upper()}@",
            ", ".join(f"{c / 255:.4f}" for c in rgb(settings[name])),
        )
    script.write_text(text)


main()
