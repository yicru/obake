# /// script
# requires-python = ">=3.11"
# dependencies = ["cairosvg==2.9.1", "numpy==2.5.5", "pillow==13.0.0"]
# ///
"""Generate the GitHub README artwork from the SVG masters and MV-01."""

import argparse
from math import cos, pi
from pathlib import Path

from generate_dither_assets import ROOT, lattice, raster
from generate_mv01 import (
    draw_app_icon,
    menu_font,
    rainbow01_scalar,
    render_mv01_halftone_wave,
)
from mv01_type import REVISION, Setting, font_path, text_mask
from PIL import Image, ImageDraw

OUT = ROOT / "mv-01/readme"
INK = "#08080a"
COLORS = ("#c4a1ff", "#8be4ff", "#9bf6d1", "#ffc2d9")


def mark(name, width, light):
    """Give the offset shadow a single flat color. Leave the masters untouched."""
    svg = (ROOT / f"{name}.svg").read_text().replace("url(#prism)", COLORS[0])
    if light:
        svg = svg.replace(INK, "#ffffff").replace('fill="white"', f'fill="{INK}"')
    return raster(svg.encode(), width)


def header(inter, archivo, light):
    theme = "light" if light else "dark"
    mark("lockup", 1046, light).save(OUT / f"lockup-{theme}.png", optimize=True)

    wave = render_mv01_halftone_wave(1920, 1080, inter, light=light, ghost=mark("mark", 218, light))
    hero = wave.crop((0, 140, 1920, 860))
    for i, line in enumerate(("Hide menu", "bar icons.")):
        mask = text_mask(archivo, line, Setting(112, 750, -0.055), 1, variations={b"Width": 125})
        hero.paste(INK if light else "white", (102, 205 + 108 * i), mask)
    sub = text_mask(inter, "Bring them back with a click.", Setting(46, 510, -0.018), 1)
    hero.paste("#46495b" if light else "#bbc1d0", (104, 464), sub)
    corners = Image.new("L", hero.size)
    ImageDraw.Draw(corners).rounded_rectangle((0, 0, 1919, 719), radius=44, fill=255)
    hero.putalpha(corners)
    hero.save(OUT / f"hero-{theme}.png", optimize=True)


def badges(inter):
    for (name, text), color in zip(
        [("macos", "macOS 26"), ("arm64", "Apple silicon"), ("swift", "Swift"), ("ci", "CI workflow")],
        COLORS,
    ):
        label = text_mask(inter, text, Setting(12, 650, -0.01), 4)
        width = label.width + 84
        image = Image.new("RGBA", (width, 96))
        ImageDraw.Draw(image).rounded_rectangle((0, 0, width - 1, 95), radius=28, fill=color)
        image.paste(INK, (42, (96 - label.height) // 2), label)
        image.save(OUT / f"{name}.png", optimize=True)


def feature_icons():
    # The ghost is the same mask used in the menu bar. The others share its 18 pt grid.
    outlines = {
        "keys": '<rect x="1" y="3" width="16" height="12" rx="3"/>'
        '<path d="M4.5 7h.5 M8.75 7h.5 M13 7h.5 M6 11h6"/>',
        "display": '<rect x="1" y="2" width="16" height="11" rx="2"/><path d="M9 13v3 M6 16h6"/>',
        "globe": '<circle cx="9" cy="9" r="8"/><ellipse cx="9" cy="9" rx="3.5" ry="8"/><path d="M1 9h16"/>',
    }
    for name, color in zip(("ghost", *outlines), COLORS):
        if name == "ghost":
            icon = raster((ROOT / "menubar-normal.svg").read_bytes(), 72)
        else:
            svg = (
                f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 18 18" fill="none" '
                f'stroke="{INK}" stroke-width="1.6" stroke-linecap="round">{outlines[name]}</svg>'
            )
            icon = raster(svg.encode(), 72)
        tile = Image.new("RGBA", (112, 112))
        ImageDraw.Draw(tile).rounded_rectangle((0, 0, 111, 111), radius=28, fill=color)
        tile.alpha_composite(icon, (20, 20))
        tile.save(OUT / f"{name}.png", optimize=True)


def demo(inter):
    """Illustrate two clicks on the ghost. Only the group left of the divider moves."""
    w, h = 1440, 240
    base = Image.new("RGB", (w, h), INK)
    draw = ImageDraw.Draw(base)
    for x, y in lattice(w, h, 20):
        radius = 2.3 + 1.7 * cos(4 * pi * x / w + 3 * y / h)
        draw.circle((x, y), radius, fill=rainbow01_scalar(x / w))
    draw.rounded_rectangle((62, 50, w - 62, 190), radius=44, fill="#191a21", outline="#535661", width=2)
    foreground = "#f6f7fa"

    def group(kinds):
        # Let the bar show through the icon cutouts.
        width = len(kinds) * 208
        mask = Image.new("L", (width, 144))
        pen = ImageDraw.Draw(mask)
        for i, kind in enumerate(kinds):
            x = 104 + i * 208
            draw_app_icon(pen, kind, x, 72, 110, 255)
            if kind == "terminal":
                pen.text((x, 70), ">_", font=menu_font(inter, 51, 680), anchor="mm", fill=255)
        return mask.resize((width // 2, 72), Image.Resampling.LANCZOS)

    left = group(["cloud", "bell", "calendar", "chat", "terminal", "sliders"])
    base.paste(foreground, (974, 84), group(["wifi", "battery"]))
    draw.text(
        (1256, 120), "10:09", font=menu_font(inter, 48, 560), anchor="mm", features=["tnum"], fill=foreground
    )
    ghosts = [
        raster((ROOT / f"menubar-{state}.svg").read_bytes(), 68).getchannel("A")
        for state in ("normal", "folded")
    ]
    pointer = raster(
        b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 36 48">'
        b'<path d="M3 3v35l9-8 6 14 7-3-6-14h13Z" stroke="white" '
        b'stroke-linejoin="round" stroke-width="2.5"/></svg>',
        42,
    )

    def frame(folded, slide, approach, pulse):
        im = base.copy()
        clip = round(700 * slide)
        if clip < left.width:
            im.paste(foreground, (110, 84), left.crop((clip, 0, left.width, 72)))
        pen = ImageDraw.Draw(im)
        divider = 775 - clip
        if divider > 110:
            pen.rounded_rectangle((divider, 88, divider + 4, 152), radius=2, fill="#aaadbb")
        if pulse:
            pen.circle((892, 120), 48, fill="#494953")
            pen.circle((892, 120), 48 + 14 * pulse, outline=COLORS[2], width=4)
        im.paste(foreground, (858, 86), ghosts[folded])
        im.paste(pointer, (round(987 - 84 * approach), round(171 - 42 * approach)), pointer)
        return im

    # One palette keeps the static dots stable and lets GIF store only the changed region.
    palette = frame(False, 0, 1, 1).quantize(colors=256)
    frames, durations = [], []

    def add(ms, *state):
        frames.append(frame(*state).quantize(palette=palette, dither=Image.Dither.NONE))
        durations.append(ms)

    for folded in (False, True):
        add(1250, folded, int(folded), 0, 0)
        for i in range(1, 11):
            add(40, folded, int(folded), (1 - cos(pi * i / 10)) / 2, 0)
        add(90, folded, int(folded), 1, 0.25)
        for i in range(1, 17):
            progress = (1 - cos(pi * i / 16)) / 2
            slide = 1 - progress if folded else progress
            add(40, not folded, slide, 1 - progress, i / 6 if i <= 6 else 0)
    frames[0].save(OUT / "toggle.png", optimize=True)
    frames[0].save(
        OUT / "toggle.gif", save_all=True, append_images=frames[1:], duration=durations, loop=0, disposal=1
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache/obake/mv-01" / REVISION)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    inter = font_path(args.cache, "Inter")
    archivo = font_path(args.cache, "Archivo")
    for light in (False, True):
        header(inter, archivo, light)
    badges(inter)
    feature_icons()
    demo(inter)
