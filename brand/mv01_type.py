"""Pinned Google Fonts and type rendering shared by MV-01 and the archived studies."""

import hashlib
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote
from urllib.request import urlopen

from PIL import Image, ImageDraw, ImageFont

# Pin the font files to the revision whose licenses are linked in README.md.
REVISION = "97b86ff6f36da243cc5de16185f9e82eebec2970"
MV_FONTS = {
    "inter": ("Inter[opsz,wght].ttf", "29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031"),
    "archivo": ("Archivo[wdth,wght].ttf", "0e094a7d3c7c4c25cf1310c4b30014f1dae9332220b1c2c88f4fa996f0b05053"),
}


def font_path(cache: Path, family: str, sources=MV_FONTS) -> Path:
    slug = family.lower().replace(" ", "")
    filename, sha = sources[slug]
    path = cache / f"{slug}.ttf"
    if path.exists():
        data = path.read_bytes()
    else:
        url = f"https://raw.githubusercontent.com/google/fonts/{REVISION}/ofl/{slug}/{quote(filename)}"
        with urlopen(url, timeout=30) as response:
            data = response.read()
    if hashlib.sha256(data).hexdigest() != sha:
        raise ValueError(f"Unexpected font contents for {family}. Check {path} and the source revision.")
    if not path.exists():
        path.write_bytes(data)
    return path


@dataclass(frozen=True)
class Setting:
    size: int
    weight: int
    tracking: float  # em, within each word


def text_mask(
    path: Path, text: str, setting: Setting, scale: float, *, variations: dict[bytes, int] | None = None
) -> Image.Image:
    """Shape the English copy with kerning, then apply subpixel tracking within words."""
    size = setting.size * scale
    factor = 4
    font = ImageFont.truetype(str(path), round(size * factor))
    axes = {b"Weight": setting.weight, b"Optical size": round(size)}
    axes.update(variations or {})
    try:
        available = font.get_variation_axes()
    except OSError:  # Static faces have no variation table.
        available = []
    if available:
        font.set_variation_by_axes(
            [
                min(axis["maximum"], max(axis["minimum"], axes.get(axis["name"], axis["default"])))
                for axis in available
            ]
        )
    pad = font.size
    mask = Image.new("L", (round(font.getlength(text)) + 2 * pad, 3 * pad))
    draw = ImageDraw.Draw(mask)
    x = pad
    for index, char in enumerate(text):
        draw.text((x, 2 * pad), char, anchor="ls", font=font, fill=255)
        # Pair advance includes the kerning adjustment of the next letter.
        following = text[index + 1 : index + 2]
        x += font.getlength(char + following) - font.getlength(following)
        if char != " " and following != " ":
            x += setting.tracking * font.size
    ink = mask.crop(mask.getbbox())
    return ink.resize((round(ink.width / factor), round(ink.height / factor)), Image.Resampling.LANCZOS)
