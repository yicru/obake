"""Rebuild only the two editorial images. Never writes the macOS asset catalog.

Adapted from hero 02 and lockup 04 in 5174918, using the final SVG outlines.
"""
from io import BytesIO
from math import cos, exp, sin, sqrt
from pathlib import Path
from xml.etree import ElementTree

import cairosvg
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
BG = "#08080a"
PALETTE = [(0, (196, 161, 255)), (.35, (139, 228, 255)),
           (.68, (155, 246, 209)), (1, (255, 194, 217))]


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


def dot_color(hue, brightness):
    hue = min(1, max(0, hue))
    for (a, left), (b, right) in zip(PALETTE, PALETTE[1:]):
        if hue <= b:
            t = (hue - a) / (b - a)
            return tuple(round(brightness * (l + (r - l) * t)) for l, r in zip(left, right))


def wave():
    # Sample the original two sinusoidal waves at each dot center. Drawing at
    # double resolution keeps circular edges smooth when scaled by GitHub.
    canvas = Image.new("RGB", (3840, 2160), BG)
    draw = ImageDraw.Draw(canvas)
    for x, y in lattice(1920, 1080, 16):
        wave_x = sin((x - 600) / 145 + cos(y / 190) * 1.35)
        wave_y = cos((y - 540) / 135 - (x - 950) / 260)
        focus = exp(-((y - 540) / 360) ** 2 - ((x - 1220) / 480) ** 2)
        fade = max(0, min(1, (x - 660) / 210))
        amplitude = fade * .85 * focus * (.50 + .42 * wave_x * wave_y)
        if amplitude > .09:
            hue = (x - 600) / 1050 + (y - 200) / 1200 * .35
            color = dot_color(hue, .32 + .68 * amplitude ** 1.3)
            draw.circle((2 * x, 2 * y), 13.76 * amplitude, fill=color)
    return canvas


def hero():
    canvas = wave()
    bar = raster((ROOT / "hero-bar.svg").read_bytes(), 1980)
    canvas.paste(bar, (1640, 996), bar)
    template = raster((ROOT / "menubar-normal.svg").read_bytes(), 84)
    canvas.paste("white", (2910, 1038, 2994, 1122), template.getchannel("A"))
    ImageDraw.Draw(canvas).text((3430, 1080), "10:09", fill="white",
                                font=ImageFont.load_default(size=60), anchor="mm")
    ghost = screened_mark("mark", 410, 15)
    canvas.paste(ghost, (2660, 914 - ghost.height), ghost)
    logo = screened_mark("lockup", 1190, 12)
    canvas.paste(logo, (192, 1080 - logo.height // 2), logo)
    canvas.resize((1920, 1080), Image.Resampling.LANCZOS).save(ROOT / "hero.png")


if __name__ == "__main__":
    hero()
    lockup = screened_mark("lockup", 2092, 16)
    plate = Image.new("RGB", (2400, 960), BG)
    plate.paste(lockup, (154, 172), lockup)
    plate.resize((1200, 480), Image.Resampling.LANCZOS).save(ROOT / "lockup-halftone.png")
