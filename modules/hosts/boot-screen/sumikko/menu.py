"""Rearrange the sumikko wallpaper around the text of a boot menu.

usage: menu.py <wallpaper> <output image> <width> <height>

The menu is written in the middle of the screen, and what it is about to boot at
the bottom, so the characters move to the sides.
"""

import sys

import numpy as np
from PIL import Image

WHITE = 255, 255, 255
# A box in the 1920x1080 wallpaper, its scale, and its new left and top
PIECES = (
    ((120, 120, 760, 295), 0.75, 70, 70),  # Logo
    ((1616, 112, 1816, 340), 1, 1650, 60),  # Sparrow
    ((525, 785, 710, 1062), 1, 300, 640),  # Pink one
    ((290, 905, 480, 1080), 1, 70, 905),  # Mint one, on the edge of the screen
    ((815, 430, 1890, 1040), 0.58, 1285, 500),  # The table
)


def main():
    source, output, width, height = sys.argv[1:]
    wallpaper = np.asarray(Image.open(source).convert("RGB"))
    # Without the noise that JPEG leaves around the lines
    clean = np.where(wallpaper.min(axis=2, keepdims=True) >= 248, 255, wallpaper)
    wallpaper = Image.fromarray(clean.astype(np.uint8))
    size = int(width), int(height)
    zoom = min(size[0] / 1920, size[1] / 1080)
    menu = Image.new("RGB", size, WHITE)
    for box, scale, left, top in PIECES:
        piece = wallpaper.crop(box)
        piece = piece.resize(
            [round(side * scale * zoom) for side in piece.size],
            Image.Resampling.LANCZOS,
        )
        menu.paste(piece, (round(left * zoom), round(top * zoom)))
    menu.save(output)


main()
