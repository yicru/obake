# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.5.5", "pillow==13.0.0"]
# ///
"""Compare 24 MV-01 treatments without replacing any production artwork."""

import argparse
import hashlib
from dataclasses import dataclass
from io import BytesIO
from pathlib import Path
from urllib.request import urlopen
from zipfile import ZipFile

from compare import HERE, REVISION, SOURCES, Setting, font_path, mv, text_mask
from PIL import Image, ImageDraw

OUT = HERE / "round-2"
GOOGLE = {
    **SOURCES,
    "familjengrotesk": (
        "FamiljenGrotesk[wght].ttf",
        "2d25fc41321a04561fab20a90fc8bc9ed4d1c0743fe8ba76cc51cd3632138b80",
    ),
    "unbounded": ("Unbounded[wght].ttf", "323b511be380c8d474ef030686b71aedde501f8d9cd46da558b7c40454372c3f"),
    "syne": ("Syne[wght].ttf", "ce5ac77142a65cab2248a1a2ebb740b1d4d9c20b52488877d3ff664d1356104a"),
    "archivo": ("Archivo[wdth,wght].ttf", "0e094a7d3c7c4c25cf1310c4b30014f1dae9332220b1c2c88f4fa996f0b05053"),
    "lexendzetta": (
        "LexendZetta[wght].ttf",
        "705ba2f80f8daf3c93b9aec2798d054e5f31cb1bded00f1706800549f47c35df",
    ),
    "bigshouldersdisplay": (
        "BigShouldersDisplay[wght].ttf",
        "60e208dc276a1c35fc5b62e94f9fb959c40c11783a9eb7548175c14b1fbeb720",
    ),
    "barlowcondensed": (
        "BarlowCondensed-Bold.ttf",
        "e476562ec9c1e16cf16475895b511f08c804f438cc9a9f80a44ea50a0eeb5b65",
    ),
    "archivonarrow": (
        "ArchivoNarrow[wght].ttf",
        "adbe027f625c8393ae0f6e174e32e233dda485bc3eda5153ce428275394ef97f",
    ),
    "oswald": ("Oswald[wght].ttf", "5b38c246e255a12f5712d640d56bcced0472466fc68983d2d0410ec0457c2817"),
    "quicksand": ("Quicksand[wght].ttf", "39c9b64223561f56aaff6062a6f04063c4fc86809ad6768722c06614d977e1cc"),
    "varelaround": (
        "VarelaRound-Regular.ttf",
        "e1e47eb66dbc2ddc106661338e712d9176c9e83c669a82fde155324823d03aa2",
    ),
    "geistmono": ("GeistMono[wght].ttf", "d00e590b8eb3a59acc329b2d044fd143ae935090b7da33199ebee27cc7de8196"),
    "spacemono": ("SpaceMono-Bold.ttf", "405e73d41afb7e5906efce206a326af5c956f38e255f35421c260e861e599c59"),
    "martianmono": (
        "MartianMono[wdth,wght].ttf",
        "c3467843ec1c2574b05fbcfd7147c7bfbcf63ddca8fc2bcb9d117f1bfb1b22e7",
    ),
    "pixelifysans": (
        "PixelifySans[wght].ttf",
        "9ba86cd010a4de309d263ceff8e8044092c9db7efda869620cb9ff1c4389e8a5",
    ),
    "silkscreen": ("Silkscreen-Bold.ttf", "768476aa712d4f5c3e18d3bce80f980a8bd3f72b7094d22ec5e768df3acfed61"),
    "tiny5": (
        "Tiny5[BLED,JITT,ROND,wdth,wght].ttf",
        "588626f2c1b164f55927c0d8123f4bc134651aad7d257da68fc19b0824b0d8fa",
    ),
    "vt323": ("VT323-Regular.ttf", "cf4de751ada78ceac033dbe16a687742939995b77bc2a052ae17a4957958594d"),
    "darkergrotesque": (
        "DarkerGrotesque[wght].ttf",
        "ed61c00a14f571096a8c03d00f91d37907df9d55da7cd7444914353ca224cb86",
    ),
    "recursive": (
        "Recursive[CASL,CRSV,MONO,slnt,wght].ttf",
        "653221ca467f4732fe6856ac493f6c409e9f56a7674abe36b2364acc89796f7c",
    ),
}
FONTSHARE = {
    "Clash Display": "c1c02f275e8863cfa4d3d45aed4803277aae8197dcca473969a573c1a84edd92",
    "Cabinet Grotesk": "7414b4594ad71ac3d236a9f8d4ab6c45c39582893b22c94e2647694fe9e29b5e",
}


def face(cache: Path, family: str) -> Path:
    if family not in FONTSHARE:
        return font_path(cache, family, GOOGLE)
    # Each user obtains their own copy directly from the foundry.
    slug = family.lower().replace(" ", "-")
    path = cache / (slug.replace("-", "") + ".ttf")
    if path.is_file():
        data = path.read_bytes()
    else:
        with (
            urlopen(f"https://api.fontshare.com/v2/fonts/download/{slug}", timeout=30) as response,
            ZipFile(BytesIO(response.read())) as archive,
        ):
            entry = next(p for p in archive.namelist() if "/Fonts/TTF/" in p and p.endswith("-Variable.ttf"))
            data = archive.read(entry)
    if hashlib.sha256(data).hexdigest() != FONTSHARE[family]:
        raise ValueError(f"Check the font version and license for {family} before updating the digest.")
    if not path.exists():
        path.write_bytes(data)
    return path


@dataclass(frozen=True)
class Treatment:
    family: str
    size: int
    leading: int  # Zero sets the headline on one line.
    weight: int
    tracking: float
    lower: bool = False
    mono: bool = False
    axes: dict[bytes, int] | None = None

    def lines(self):
        lines = ["hide menu" if self.lower else "Hide menu", "bar icons."]
        return lines if self.leading else [" ".join(lines)]

    def headline(self, path):
        setting = Setting(self.size, self.weight, self.tracking)
        return [text_mask(path, line, setting, 1, variations=self.axes) for line in self.lines()]


GROUPS = {
    "Display grotesk": [
        Treatment("Clash Display", 109, 98, 605, -0.030, mono=True),
        Treatment("Cabinet Grotesk", 116, 100, 840, -0.015, lower=True),
        Treatment("Familjen Grotesk", 102, 99, 505, 0.030),
    ],
    "Wide": [
        Treatment("Unbounded", 85, 91, 655, -0.036, lower=True),
        Treatment("Syne", 73, 81, 800, -0.032, mono=True),
        Treatment("Archivo", 98, 94, 750, -0.055, axes={b"Width": 125}),
        Treatment("Lexend Zetta", 73, 88, 500, -0.074, lower=True, mono=True),
    ],
    "Condensed": [
        Treatment("Big Shoulders Display", 94, 0, 750, -0.017),
        Treatment("Barlow Condensed", 117, 99, 700, 0.023, lower=True, mono=True),
        Treatment("Archivo Narrow", 86, 0, 525, -0.016, lower=True),
        Treatment("Oswald", 105, 102, 540, 0.035, mono=True),
    ],
    "Rounded": [
        Treatment("Quicksand", 104, 98, 675, -0.029, lower=True),
        Treatment("Varela Round", 100, 98, 400, -0.043),
        Treatment("Outfit", 107, 99, 775, -0.027, lower=True, mono=True),
    ],
    "Monospaced": [
        Treatment("Geist Mono", 94, 95, 545, -0.055, lower=True),
        Treatment("Space Mono", 90, 95, 700, -0.022, mono=True),
        Treatment("Martian Mono", 89, 100, 740, 0.023, axes={b"Width": 75}),
    ],
    "Pixel": [
        Treatment("Pixelify Sans", 105, 95, 570, -0.009, lower=True, mono=True),
        Treatment("Silkscreen", 75, 80, 700, -0.039),
        Treatment("Tiny5", 112, 97, 440, 0.012, lower=True, axes={b"Width": 110}),
        Treatment("VT323", 89, 0, 400, -0.020, mono=True),
    ],
    "Expressive": [
        Treatment("Bricolage Grotesque", 111, 99, 740, 0.009, axes={b"Width": 83}),
        Treatment("Darker Grotesque", 135, 100, 815, -0.018, lower=True, mono=True),
        Treatment("Recursive", 100, 97, 770, -0.045, axes={b"Casual": 1}),
    ],
}

ACCENTS = ("#9BF6D1", "#8BE4FF", "#C4A1FF", "#FFC2D9", "#9BF6D1", "#8BE4FF", "#C4A1FF")
SUBTLE = "#B2B6C2"
DARK = "#111216"


def copy_layer(study, paths, template):
    """Render once. Both the hero and the type specimen use the very same pixels."""
    layer, x, top, _ = template
    # Close up the space around a single line, keeping the block centred.
    inset = 0 if study.leading else 40
    if inset:
        ink = Image.new("RGBA", layer.size)
        ink.paste(layer.crop((0, 0, 1920, 540)), (0, inset))
        ink.paste(layer.crop((0, 540, 1920, 1080)), (0, 540 - inset))
    else:
        ink = layer.copy()
    lines = study.headline(paths[study.family])
    y = top + 228 - (lines[0].height + study.leading) // 2
    for i, line in enumerate(lines):
        if line.width > (690 if not study.leading else 635 if i == 0 else 545):
            raise ValueError(f"Headline overlaps the wave or menu in {study.family}")
        ink.paste("white", (x, y + i * study.leading), line)
    if study.mono:
        sub = text_mask(paths["Geist Mono"], "Bring them back with a click.", Setting(30, 445, -0.025), 1)
    else:
        sub = text_mask(paths["Inter"], "Bring them back with a click.", Setting(36, 435, -0.016), 1)
    ink.paste("#A6ADBE", (x, top + 354 - inset), sub)
    button = text_mask(paths["Inter"], "Download for macOS", Setting(25, 630, -0.012), 1)
    ink.paste(
        "#08080A", (x + (318 - button.width) // 2, top + 449 - inset + (68 - button.height) // 2), button
    )
    return ink


def label(draw, inter, xy, text, size, weight=510, fill="white", anchor="lm"):
    draw.text(xy, text, font=mv.menu_font(inter, size, weight), anchor=anchor, fill=fill, features=["tnum"])


def board(inter, size, title, right):
    canvas = Image.new("RGB", size, DARK)
    draw = ImageDraw.Draw(canvas)
    logo = mv.extract_01_lockup_rgba(206)
    canvas.paste(logo, (44, 34), logo)
    label(draw, inter, (286, 64), title, 44, 600)
    label(draw, inter, (size[0] - 44, 64), right, 26, 510, SUBTLE, "rm")
    draw.line((44, 124, size[0] - 44, 124), fill="#3C3D45", width=2)
    return canvas, draw


def render(cache, export):
    families = {s.family for group in GROUPS.values() for s in group} | {"Inter"}
    paths = {family: face(cache, family) for family in sorted(families)}
    inter = paths["Inter"]
    background = Image.open(HERE.parent / "hero-1920x1080.png").convert("RGBA")
    template = mv.place_lockup(Image.new("RGBA", background.size), download=True)
    overview, grid = board(
        inter, (3232, 3460), "Headline studies", "MV-01    /    07 directions    /    24 treatments"
    )
    n = 0
    for group_no, (category, studies) in enumerate(GROUPS.items(), 1):
        color = ACCENTS[group_no - 1]
        sheet, row = board(
            inter,
            (1900, 166 + 660 * len(studies)),
            category,
            f"MV-01    /    {group_no:02} of 07    /    Hero at 50%    +    Type at 100%",
        )
        for index, study in enumerate(studies):
            x, y = 44 + n % 4 * 792, 146 + n // 4 * 548
            n += 1
            copy = copy_layer(study, paths, template)
            hero = Image.alpha_composite(background, copy).convert("RGB")
            if export:
                hero.save(export / f"{n:02}-{study.family.lower().replace(' ', '-')}.png")

            # All treatments at the same 40% scale for the overview.
            tracking = f"{study.tracking:+.3f} em".replace("-", "−")
            specs = f"{study.weight}    /    {tracking}"
            label(grid, inter, (x, y + 24), f"{n:02}", 31, 640, color)
            label(grid, inter, (x + 60, y + 24), study.family, 31, 615)
            label(grid, inter, (x + 768, y + 24), specs, 24, 500, SUBTLE, "rm")
            label(grid, inter, (x, y + 64), category, 23, 540, color)
            overview.paste(hero.resize((768, 432), Image.Resampling.LANCZOS), (x, y + 94))

            # Each direction gets a full-size crop of the actual copy alongside the composition.
            ry = 146 + 660 * index
            label(row, inter, (44, ry + 45), f"{n:02}", 38, 640, color)
            label(row, inter, (120, ry + 45), study.family, 38, 610)
            size = f"{study.size}/{study.leading} px" if study.leading else f"{study.size} px, one line"
            axes = [f"{key.decode()} {value}" for key, value in (study.axes or {}).items()]
            label(row, inter, (1004, ry + 45), "    /    ".join([size, *axes]), 25, 480, SUBTLE, "rm")
            label(
                row,
                inter,
                (1036, ry + 45),
                f"Weight {study.weight}    /    Tracking {tracking}",
                25,
                520,
                "white",
            )
            label(
                row,
                inter,
                (1856, ry + 45),
                "Sub    /    " + ("Geist Mono" if study.mono else "Inter"),
                25,
                480,
                SUBTLE,
                "rm",
            )
            sheet.paste(hero.resize((960, 540), Image.Resampling.LANCZOS), (44, ry + 92))
            detail = copy.crop((48, 278, 868, 818))
            sheet.paste("#08080A", (1036, ry + 92, 1856, ry + 632))
            sheet.paste(detail, (1036, ry + 92), detail)
        sheet.save(OUT / f"{group_no:02}-{category.lower().replace(' ', '-')}.png")
    overview.save(OUT / "overview.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache/obake/mv-01" / REVISION)
    parser.add_argument("--export", type=Path, help="Optional directory for all 24 full-size hero PNGs")
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    if args.export:
        args.export.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(exist_ok=True)
    render(args.cache, args.export)
