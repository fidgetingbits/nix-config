"""Cut the sumikko scene out of its wallpaper and fill in its Plymouth script.

usage: generate.py <settings.json> <image dir> <output script> <script template>

Coordinates are pixels of the 1920x1080 wallpaper.
"""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SIZE = 1920, 1080
BROWN = 124, 94, 72
WHITE = 255, 255, 255
SHADOW = 254, 243, 219

# What moves: a box around it, and a point inside of it
PARTS = {
    "sparrow": ((1624, 118, 1812, 336), (1720, 260)),
    "mint": ((290, 905, 476, 1080), (390, 1030)),
    "pink": ((526, 790, 706, 1060), (625, 960)),
    "nigiri": ((634, 150, 746, 228), (690, 205)),
    "note": ((1648, 520, 1680, 562), (1661, 550)),
}
# The small lines that show movement
LINES = {
    "sparrow": (1776, 138, 1800, 164),
    "mint": (294, 962, 319, 992),
    "pink": (529, 990, 555, 1022),
}
MARGIN = 12
TILTS = {"sparrow": 5, "mint": 2, "pink": 3}  # Degrees to either side

# The middle of both eyes of whoever blinks
EYES = {
    "bear": ((974.5, 678), (1070.5, 677.5)),
    "tonkatsu": ((1194, 609), (1287, 609)),
    "penguin": ((1428.5, 617), (1528, 618.5)),
    "tapioca": ((1455, 503), (1499.5, 504.5)),
    "bundle": ((897.5, 884.5), (939, 883)),
    "leaf": ((1751.5, 835), (1799, 834)),
}


def cut_out(wallpaper, box, inside):
    """A mask of the part around a point."""
    pixels = np.asarray(wallpaper.crop(box)).astype(int)
    paper = pixels.min(axis=2) >= 238
    paper |= np.abs(pixels - SHADOW).max(axis=2) <= 12
    # Paper that is enclosed by an outline belongs to the part. The border leads
    # around the corners, but not in from below, where the wallpaper ends.
    area = np.full((paper.shape[0] + 1, paper.shape[1] + 2), 255, np.uint8)
    area[1:, 1:-1] = np.where(paper, 255, 0)
    area = Image.fromarray(area).copy()
    for start in (0, 0), (area.width - 1, 0):
        if area.getpixel(start) == 255:
            ImageDraw.floodfill(area, start, 128)
    solid = np.where(np.asarray(area) == 128, 0, 255).astype(np.uint8)
    solid = Image.fromarray(solid).copy()
    ImageDraw.floodfill(solid, (inside[0] - box[0] + 1, inside[1] - box[1] + 1), 128)
    solid = np.asarray(solid)[1:, 1:-1]
    return Image.fromarray(np.where(solid == 128, 255, 0).astype(np.uint8))


def main():
    settings_file, image_dir, script, template = map(Path, sys.argv[1:])
    settings = json.loads(settings_file.read_text())
    zoom = settings["zoom"]
    wallpaper = Image.open(settings["picture"]).convert("RGB")
    if wallpaper.size != SIZE:
        sys.exit(f"the wallpaper has to be {SIZE[0]}x{SIZE[1]}, not {wallpaper.size}")

    # Clean paper, without the noise that JPEG leaves around the lines
    pixels = np.asarray(wallpaper)
    clean = np.where(pixels.min(axis=2, keepdims=True) >= 248, 255, pixels)
    wallpaper = Image.fromarray(clean.astype(np.uint8))

    values = []

    def enlarge(image):
        size = [max(1, round(side * zoom)) for side in image.size]
        return image.resize(size, Image.Resampling.LANCZOS)

    def save(name, image):
        image.save(image_dir / f"{name}.png")

    def position(name, box):
        values.append(f"{name}.x = {(box[0] + box[2]) / 2};")
        values.append(f"{name}.y = {(box[1] + box[3]) / 2};")

    background = wallpaper.copy()
    paint = ImageDraw.Draw(background)
    for name, (box, inside) in PARTS.items():
        mask = cut_out(wallpaper, box, inside)
        # Room to turn, and more of whoever stands on the edge of the screen
        left, top, right, bottom = mask.getbbox()
        bounds = left - MARGIN, top - MARGIN, right + MARGIN, bottom + MARGIN
        area = tuple(box[i % 2] + bounds[i] for i in range(4))
        picture = Image.new("RGB", (area[2] - area[0], area[3] - area[1]), WHITE)
        picture.paste(wallpaper.crop(box), (-bounds[0], -bounds[1]), mask)
        alpha = Image.new("L", picture.size)
        alpha.paste(mask, (-bounds[0], -bounds[1]))
        if box[3] == SIZE[1]:
            last = picture.height - MARGIN - 1
            for image in picture, alpha:
                row = image.crop((0, last, image.width, last + 1))
                image.paste(row.resize((image.width, MARGIN)), (0, last + 1))
        picture = enlarge(picture)
        picture.putalpha(enlarge(alpha))
        position(name, area)

        if name in TILTS:
            for frame in range(3):
                turned = picture.rotate(
                    TILTS[name] * (1 - frame),
                    Image.Resampling.BICUBIC,
                    fillcolor=(*WHITE, 0),
                )
                save(f"{name}{frame}", turned)
        else:
            save(name, picture)
        if name == "nigiri":
            width, height = picture.size
            for pose, wide, high in ("stretched", 0.93, 1.1), ("squashed", 1.1, 0.8):
                size = round(width * wide), round(height * high)
                save(f"nigiri_{pose}", picture.resize(size, Image.Resampling.LANCZOS))
        paint.rectangle((box[0], box[1], box[2] - 1, box[3] - 1), WHITE)
    for name, box in LINES.items():
        save(f"{name}_lines", enlarge(wallpaper.crop(box)))
        position(f"{name}_lines", box)
    paint.ellipse((568, 1021, 688, 1055), SHADOW)  # Under the pink one
    enlarge(background).save(image_dir / "background.png")

    # The same faces with their eyes closed
    for index, eyes in enumerate(EYES.values()):
        (left, first), (right, second) = eyes
        box = (int(left) - 13, int(min(first, second)) - 10)
        box += (int(right) + 14, int(max(first, second)) + 11)
        face = enlarge(background.crop(box))
        skin = tuple(int(c) for c in np.median(np.asarray(face), axis=(0, 1)))
        paint = ImageDraw.Draw(face)
        for x, y in eyes:
            x, y = (x - box[0]) * zoom, (y - box[1]) * zoom
            paint.ellipse(
                (x - 9 * zoom, y - 8 * zoom, x + 9 * zoom, y + 8 * zoom), skin
            )
            paint.arc(
                (x - 7 * zoom, y - 6 * zoom, x + 7 * zoom, y + 3 * zoom),
                20,
                160,
                BROWN,
                round(2.6 * zoom),
            )
        save(f"blink{index}", face)
        values.append(f"blink[{index}].x = {(box[0] + box[2]) / 2};")
        values.append(f"blink[{index}].y = {(box[1] + box[3]) / 2};")
    values.append(f"blink_count = {len(EYES)};")

    dot = Image.new("RGBA", (96, 96), (*BROWN, 0))
    ImageDraw.Draw(dot).ellipse((2, 2, 93, 93), BROWN)
    size = round(18 * zoom)
    save("dot", dot.resize((size, size), Image.Resampling.LANCZOS))

    if settings["prompt"]:
        font = ImageFont.truetype(settings["font"], round(38 * zoom))
        prompt = Image.new("RGBA", font.getbbox(settings["prompt"])[2:], (*BROWN, 0))
        ImageDraw.Draw(prompt).text((0, 0), settings["prompt"], BROWN, font)
        save("prompt", prompt)
    values.append(f"prompt.drawn = {int(bool(settings['prompt']))};")

    text = template.read_text()
    for name, value in {
        "PARTS": "\n".join(values),
        "ZOOM": str(zoom),
        "TEXT": ", ".join(f"{c / 255:.4f}" for c in BROWN),
    }.items():
        text = text.replace(f"@{name}@", value)
    script.write_text(text)


main()
