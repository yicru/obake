# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.5.5", "pillow==13.0.0"]
# ///
"""Render the eight MV-01 studies and a contact sheet. No installed fonts needed."""

import argparse
import hashlib
import sys
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote
from urllib.request import urlopen

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1]))
import generate_mv01 as mv

# Pin the font files to the revision whose licenses are linked in README.md.
REVISION = "97b86ff6f36da243cc5de16185f9e82eebec2970"
SOURCES = {
    "inter": ("Inter[opsz,wght].ttf", "29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031"),
    "outfit": ("Outfit[wght].ttf", "fc7287273e66929776e2ba54f144fe699080bec29f61bf649d70d871468aeade"),
    "geist": ("Geist[wght].ttf", "73894e0448cae90a92b6c2f8732b7bb9acb7b94c418bff559dad4a18e1de9659"),
    "onest": ("Onest[wght].ttf", "966c5c29b4755da84b6854d5c21dd4eaa2420225d0e9874de602de176d4a9f31"),
    "plusjakartasans": (
        "PlusJakartaSans[wght].ttf",
        "89b3fb38aa0d275d7a731d0d817a4f1622b316b4d7fbdedcf02ee9099ff68bc8",
    ),
    "manrope": ("Manrope[wght].ttf", "3ae11c49db0455a3cc33e37d380f20fdb8c7f8b41dc07625c177e3d87a9d6ae6"),
    "intertight": (
        "InterTight[wght].ttf",
        "b81b73dcb64df3c230cabade7df6c5773bf863233f24c9ee51087519f1f88b6f",
    ),
    "spacegrotesk": (
        "SpaceGrotesk[wght].ttf",
        "acad6de1fc93436f5c0f1f4137751ef04f1aea3063e7036535970ffcfbd79f72",
    ),
    "bricolagegrotesque": (
        "BricolageGrotesque[opsz,wdth,wght].ttf",
        "413e7357809ddd12fd80a96a8a396de0e401638d4acd3cb3e37532f0472ac682",
    ),
}


def font_path(cache: Path, family: str, sources=SOURCES) -> Path:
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


@dataclass(frozen=True)
class Study:
    family: str
    heading: Setting
    leading: int  # baseline distance at 1920 px
    sub: Setting
    button: Setting

    @property
    def slug(self):
        return self.family.lower().replace(" ", "-")


STUDIES = (
    Study("Outfit", Setting(101, 655, -0.023), 96, Setting(37, 430, -0.008), Setting(26, 600, -0.010)),
    Study("Geist", Setting(98, 650, -0.040), 95, Setting(36, 425, -0.014), Setting(25, 590, -0.012)),
    Study("Onest", Setting(98, 680, -0.037), 96, Setting(36, 425, -0.014), Setting(25, 600, -0.012)),
    Study(
        "Plus Jakarta Sans", Setting(95, 745, -0.032), 98, Setting(35, 480, -0.012), Setting(24, 675, -0.010)
    ),
    Study("Manrope", Setting(98, 765, -0.035), 97, Setting(36, 485, -0.010), Setting(25, 690, -0.008)),
    Study("Inter Tight", Setting(98, 665, -0.018), 96, Setting(38, 445, -0.004), Setting(26, 620, -0.004)),
    Study("Space Grotesk", Setting(99, 665, -0.043), 97, Setting(35, 450, -0.016), Setting(24, 630, -0.013)),
    Study(
        "Bricolage Grotesque",
        Setting(105, 665, -0.022),
        98,
        Setting(37, 465, -0.007),
        Setting(25, 610, -0.008),
    ),
)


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


def apply_type(canvas: Image.Image, study: Study, path: Path, *, download: bool) -> Image.Image:
    image, x, top, scale = mv.place_lockup(canvas, download=download)
    for index, line in enumerate(("Hide menu", "bar icons.")):
        ink = text_mask(path, line, study.heading, scale)
        baseline = top + round((216 + index * study.leading) * scale)
        image.paste("white", (x, baseline - ink.height), ink)
    sub = text_mask(path, "Bring them back with a click.", study.sub, scale)
    image.paste("#A6ADBE", (x, top + round(354 * scale)), sub)
    if download:
        button = text_mask(path, "Download for macOS", study.button, scale)
        if button.width > 278:
            raise ValueError(f"Button needs more margin for {study.family}")
        image.paste("#08080A", (x + (318 - button.width) // 2, top + 449 + (68 - button.height) // 2), button)
    return image.convert("RGB")


LEFT, HERO, DETAIL = 60, 460, 1180
ROW, FIRST = 426, 212
MINT, SECONDARY = "#9BF6D1", "#A6ADBE"


def comparison(inter: Path) -> Image.Image:
    board = Image.new("RGB", (1820, FIRST + ROW * len(STUDIES) + 24), "#111216")
    draw = ImageDraw.Draw(board)
    logo = mv.extract_01_lockup_rgba(228)
    board.paste(logo, (LEFT, 40), logo)
    draw.text((332, 73), "Headline studies", anchor="lm", fill="white", font=mv.menu_font(inter, 49, 580))
    draw.text(
        (1760, 73), "MV-01   /   08 families", anchor="rm", fill=SECONDARY, font=mv.menu_font(inter, 27, 490)
    )
    for x, caption in [
        (LEFT, "Typeface"),
        (HERO, "Hero  ·  35%"),
        (DETAIL, "Headline and subheading  ·  100%"),
    ]:
        draw.text((x, 174), caption, font=mv.menu_font(inter, 25, 530), fill=SECONDARY, anchor="lm")

    for index, study in enumerate(STUDIES, 1):
        y = FIRST + ROW * (index - 1)
        draw.line((LEFT, y, 1760, y), fill="#393A42", width=2)
        with Image.open(HERE / study.slug / "hero-1920x1080-copy.png") as hero:
            board.paste(hero.resize((672, 378), Image.Resampling.LANCZOS), (HERO, y + 24))
            # Isolate both lines and the subheading between the logo and the pill.
            board.paste("#08080A", (DETAIL, y + 24, 1760, y + 402))
            board.paste(hero.crop((62, 382, 642, 738)), (DETAIL, y + 35))
        picked = index <= 2
        label = f"{index:02}" + ("   /   Shortlist" if picked else "")
        draw.text(
            (LEFT, y + 84),
            label,
            font=mv.menu_font(inter, 24, 560),
            fill=MINT if picked else SECONDARY,
            anchor="lm",
            features=["tnum"],
        )
        draw.text((LEFT, y + 147), study.family, font=mv.menu_font(inter, 34, 620), fill="white", anchor="lm")
        spec = study.heading
        for i, value in enumerate(
            (
                f"{spec.size} px  /  {study.leading} px",
                f"Weight {spec.weight}",
                f"Tracking −{abs(spec.tracking):.3f} em",
            )
        ):
            draw.text(
                (LEFT, y + 229 + i * 45),
                value,
                font=mv.menu_font(inter, 25, 460),
                fill=SECONDARY,
                anchor="lm",
                features=["tnum"],
            )
    return board


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache/obake/mv-01" / REVISION)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    inter = font_path(args.cache, "Inter")
    hero = mv.render_mv01_halftone_wave(1920, 1080, inter)
    card = mv.render_mv01_halftone_wave(1200, 630, inter)
    for study in STUDIES:
        path = font_path(args.cache, study.family)
        folder = HERE / study.slug
        folder.mkdir(exist_ok=True)
        apply_type(hero, study, path, download=True).save(folder / "hero-1920x1080-copy.png")
        apply_type(card, study, path, download=False).save(folder / "ogp-1200x630.png")
    comparison(inter).save(HERE / "comparison.png")
