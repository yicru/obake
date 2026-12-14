"""Rebuild the alternate halftone lockup from concept 04 at 5174918."""
from io import BytesIO
from math import sqrt
from pathlib import Path
from xml.etree import ElementTree

import cairosvg
from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent
BG = "#08080a"


def lattice(width, height, pitch):
    """Square screen turned by 45 degrees, with alternate rows offset."""
    step = pitch / sqrt(2)
    for row in range(int(height / step) + 2):
        for col in range(row % 2, int(width / step) + 2, 2):
            yield col * step, row * step


def raster(svg, width):
    data = cairosvg.svg2png(bytestring=svg, output_width=width)
    return Image.open(BytesIO(data)).convert("RGBA")


def screened_mark(name, width, pitch):
    # Screen only the offset layer. Redraw the vector foreground over it so
    # the contours, eyes and lettering never pick up any of the dots.
    svg = (ROOT / f"{name}.svg").read_bytes()
    master = raster(svg, width)
    tree = ElementTree.fromstring(svg)
    tree.remove(tree.find("./{*}path[@id='mark-shadow']"))
    face = raster(ElementTree.tostring(tree), width)
    mask = Image.new("L", master.size)
    draw = ImageDraw.Draw(mask)
    for x, y in lattice(master.width * 142 / int(tree.get("width")), master.height, pitch):
        draw.circle((x, y), pitch * .42, fill=255)
    master.putalpha(ImageChops.multiply(master.getchannel("A"), mask))
    return Image.alpha_composite(master, face)


if __name__ == "__main__":
    lockup = screened_mark("lockup", 2092, 16)
    plate = Image.new("RGB", (2400, 960), BG)
    plate.paste(lockup, (154, 172), lockup)
    plate.resize((1200, 480), Image.Resampling.LANCZOS).save(ROOT / "lockup-halftone.png")
