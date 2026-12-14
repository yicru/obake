# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.5.5", "pillow==13.0.0"]
# ///
"""Render the selected MV-01 wave, English hero and social card.

Adapted from docs/brand-mv-01/scripts/generate_mv01.py at 78bbb3f.
All output images stay under brand/mv-01. The app uses separate flat artwork.
"""

import argparse
import math
from pathlib import Path

import numpy as np
from mv01_type import REVISION, Setting, font_path, text_mask
from PIL import Image, ImageDraw, ImageFilter, ImageFont, features

OUT = Path(__file__).resolve().parent / "mv-01"
SRC_ICON_01 = OUT / "sources/icon.png"
SRC_LOCKUP_01 = OUT / "sources/lockup.png"
BG_RGB = np.array([8, 8, 10], dtype=np.uint8)

# Exact locked 01 rainbow stops (#C4A1FF -> #8BE4FF -> #9BF6D1 -> #FFC2D9)
PALETTE_01_STOPS = np.array([0.0, 0.34, 0.68, 1.0], dtype=np.float32)
PALETTE_01_RGB = np.array(
    [
        [196, 161, 255],  # #C4A1FF lavender
        [139, 228, 255],  # #8BE4FF sky cyan
        [155, 246, 209],  # #9BF6D1 mint
        [255, 194, 217],  # #FFC2D9 peach rose
    ],
    dtype=np.float32,
)


def rainbow01_field(t: np.ndarray) -> np.ndarray:
    t_clip = np.clip(t, 0.0, 1.0)
    out = np.zeros(t_clip.shape + (3,), dtype=np.float32)
    for c in range(3):
        out[..., c] = np.interp(t_clip, PALETTE_01_STOPS, PALETTE_01_RGB[:, c])
    return out


def rainbow01_scalar(t: float) -> tuple[int, int, int]:
    t_c = max(0.0, min(1.0, t))
    return tuple(round(float(np.interp(t_c, PALETTE_01_STOPS, PALETTE_01_RGB[:, c]))) for c in range(3))


def opacity(brightness):
    return np.clip((brightness.astype(np.float32) - 14.0) / 36.0 * 255.0, 0, 255).astype(np.uint8)


def extract_01_ghost_rgba(height: int, mono_white: bool = False) -> Image.Image:
    im = Image.open(SRC_ICON_01).convert("RGB")
    arr = np.asarray(im)
    maxc = arr.max(axis=2)
    minc = arr.min(axis=2)
    white_body = (minc >= 230) & ((maxc - minc) <= 22)
    x0, y0, x1, y1 = Image.fromarray((maxc > 24).astype(np.uint8)).getbbox()
    x0, y0, x1, y1 = x0 - 4, y0 - 4, x1 + 4, y1 + 4

    if mono_white:
        # Pure monochrome white template mark (no rainbow shadow, crisp black eyes)
        w_crop = white_body[y0:y1, x0:x1]
        wy, wx = np.where(w_crop)
        cy0, cy1 = max(0, wy.min() - 2), min(w_crop.shape[0], wy.max() + 3)
        cx0, cx1 = max(0, wx.min() - 2), min(w_crop.shape[1], wx.max() + 3)
        sub_a = w_crop[cy0:cy1, cx0:cx1].astype(np.uint8) * 255
        rgba = np.zeros((sub_a.shape[0], sub_a.shape[1], 4), dtype=np.uint8)
        rgba[..., :3] = 255
        rgba[..., 3] = sub_a
        crop = Image.fromarray(rgba)
    else:
        sub_a = opacity(maxc[y0:y1, x0:x1])
        sub_rgb = arr[y0:y1, x0:x1].copy()
        # Preserve opaque black eyes over the field of dots.
        mask = Image.fromarray((sub_a < 128).astype(np.uint8)).copy()
        ImageDraw.floodfill(mask, (0, 0), 2)
        interior_holes = np.asarray(mask) == 1
        sub_a[interior_holes] = 255
        sub_rgb[interior_holes] = BG_RGB
        rgba = np.dstack([sub_rgb, sub_a])
        crop = Image.fromarray(rgba)

    cw, ch = crop.size
    nw = max(1, round(cw * height / ch))
    return crop.resize((nw, height), Image.Resampling.LANCZOS)


def extract_01_lockup_rgba(target_w: int) -> Image.Image:
    im = Image.open(SRC_LOCKUP_01).convert("RGB")
    rgb = np.asarray(im)
    maxc = rgb.max(axis=2)
    x0, y0, x1, y1 = Image.fromarray((maxc > 28).astype(np.uint8)).getbbox()
    bounds = (slice(y0 - 4, y1 + 4), slice(x0 - 4, x1 + 4))
    crop = Image.fromarray(np.dstack([rgb[bounds], opacity(maxc[bounds])]))
    cw, ch = crop.size
    nh = max(1, round(ch * target_w / cw))
    return crop.resize((target_w, nh), Image.Resampling.LANCZOS)


def menu_font(inter: Path, size: int, weight: int):
    if not features.check("raqm"):
        raise RuntimeError("Install Pillow with libraqm for OpenType tabular figures.")
    face = ImageFont.truetype(str(inter), size)
    face.set_variation_by_axes([14, weight])
    return face


def draw_app_icon(draw: ImageDraw.ImageDraw, kind: str, cx: int, cy: int, s: int, color):
    r = s // 2
    lw = max(2, s // 11)
    bg_fill = 0 if isinstance(color, int) else (16, 17, 21, 255)
    if kind == "cloud":
        draw.ellipse([cx - r, cy - r // 4, cx - r // 6, cy + r // 2 + 1], outline=color, width=lw)
        draw.ellipse([cx - r // 2, cy - int(r * 0.75), cx + r // 2, cy + r // 3], outline=color, width=lw)
        draw.ellipse([cx + r // 8, cy - r // 4, cx + r, cy + r // 2 + 1], outline=color, width=lw)
        draw.rectangle([cx - r // 2, cy - r // 6, cx + r // 2, cy + r // 2 - 1], fill=bg_fill)
        draw.line(
            [(cx - int(r * 0.65), cy + r // 2), (cx + int(r * 0.65), cy + r // 2)], fill=color, width=lw
        )
    elif kind == "bell":
        draw.arc(
            [cx - int(r * 0.68), cy - int(r * 0.8), cx + int(r * 0.68), cy + int(r * 0.6)],
            180,
            360,
            fill=color,
            width=lw,
        )
        draw.line(
            [(cx - int(r * 0.68), cy - int(r * 0.1)), (cx - int(r * 0.82), cy + int(r * 0.48))],
            fill=color,
            width=lw,
        )
        draw.line(
            [(cx + int(r * 0.68), cy - int(r * 0.1)), (cx + int(r * 0.82), cy + int(r * 0.48))],
            fill=color,
            width=lw,
        )
        draw.line(
            [(cx - int(r * 0.85), cy + int(r * 0.48)), (cx + int(r * 0.85), cy + int(r * 0.48))],
            fill=color,
            width=lw,
        )
        draw.arc(
            [cx - int(r * 0.25), cy + int(r * 0.36), cx + int(r * 0.25), cy + int(r * 0.82)],
            0,
            180,
            fill=color,
            width=lw,
        )
    elif kind == "calendar":
        draw.rounded_rectangle(
            [cx - int(r * 0.82), cy - int(r * 0.72), cx + int(r * 0.82), cy + int(r * 0.78)],
            radius=max(3, s // 7),
            outline=color,
            width=lw,
        )
        draw.line(
            [(cx - int(r * 0.82), cy - int(r * 0.22)), (cx + int(r * 0.82), cy - int(r * 0.22))],
            fill=color,
            width=lw,
        )
        for gx in (-0.42, 0.0, 0.42):
            for gy in (0.12, 0.46):
                px, py = int(cx + r * gx), int(cy + r * gy)
                d = max(1, lw // 2 + 1)
                draw.ellipse([px - d, py - d, px + d, py + d], fill=color)
    elif kind == "chat":
        draw.rounded_rectangle(
            [cx - int(r * 0.85), cy - int(r * 0.68), cx + int(r * 0.85), cy + int(r * 0.48)],
            radius=max(4, s // 5),
            outline=color,
            width=lw,
        )
        draw.polygon(
            [
                (cx - int(r * 0.35), cy + int(r * 0.45)),
                (cx - int(r * 0.62), cy + int(r * 0.82)),
                (cx - int(r * 0.05), cy + int(r * 0.45)),
            ],
            fill=color,
        )
    elif kind == "terminal":
        draw.rounded_rectangle(
            [cx - int(r * 0.88), cy - int(r * 0.68), cx + int(r * 0.88), cy + int(r * 0.68)],
            radius=max(3, s // 6),
            outline=color,
            width=lw,
        )
    elif kind == "sliders":
        for dy, kx in [(-0.34, -0.25), (0.34, 0.25)]:
            y = int(cy + r * dy)
            draw.line([(cx - int(r * 0.82), y), (cx + int(r * 0.82), y)], fill=color, width=lw)
            kx_px = int(cx + r * kx)
            kr = max(3, int(r * 0.24))
            draw.ellipse([kx_px - kr, y - kr, kx_px + kr, y + kr], fill=bg_fill, outline=color, width=lw)
    elif kind == "wifi":
        dot_y = cy + int(r * 0.48)
        for rad in (1.12, 0.74, 0.38):
            rr = int(r * rad)
            draw.arc([cx - rr, dot_y - rr, cx + rr, dot_y + rr], 228, 312, fill=color, width=lw)
        d = max(2, lw - 1)
        draw.ellipse([cx - d, dot_y - d, cx + d, dot_y + d], fill=color)
    elif kind == "battery":
        bw = int(r * 1.15)
        bh = int(r * 0.56)
        draw.rounded_rectangle(
            [cx - bw, cy - bh, cx + bw - 3, cy + bh], radius=max(3, s // 8), outline=color, width=lw
        )
        pad = lw + 2
        draw.rounded_rectangle(
            [cx - bw + pad, cy - bh + pad, cx + bw - 3 - pad, cy + bh - pad],
            radius=max(1, s // 14),
            fill=color,
        )
        draw.rounded_rectangle(
            [cx + bw - 1, cy - bh // 2, cx + bw + max(3, lw + 1), cy + bh // 2], radius=2, fill=color
        )


def draw_menubar_right_01(
    canvas: Image.Image,
    bar_cy: int,
    bar_right: int,
    icon_h: int,
    inter: Path,
) -> tuple[int, int]:
    """
    Draw crisp macOS right system cluster (divider |, monochrome flat obake template icon,
    Wi-Fi, battery, 10:09). Returns (div_x, ghost_cx).
    """
    draw = ImageDraw.Draw(canvas)
    clock = menu_font(inter, round(icon_h * 0.87), 560)
    # Keep the icon cluster in the original 10:09 slot, independently of digit widths.
    cw = int(2.8 * icon_h) - 1
    clock_x = bar_right - int(icon_h * 1.05) - cw
    draw.text(
        (clock_x + cw // 2, bar_cy),
        "10:09",
        anchor="mm",
        font=clock,
        features=["tnum"],
        fill=(244, 246, 250, 255),
    )

    bat_cx = clock_x - int(icon_h * 1.55)
    draw_app_icon(draw, "battery", bat_cx, bar_cy, int(icon_h * 0.92), (244, 246, 250, 255))

    wifi_cx = bat_cx - int(icon_h * 1.85)
    draw_app_icon(draw, "wifi", wifi_cx, bar_cy, int(icon_h * 0.92), (244, 246, 250, 255))

    # The menu bar mark stays monochrome.
    ghost = extract_01_ghost_rgba(int(icon_h * 0.98), mono_white=True)
    gw, gh = ghost.size
    ghost_cx = wifi_cx - int(icon_h * 1.55)
    canvas.alpha_composite(ghost, (ghost_cx - gw // 2, bar_cy - gh // 2))

    div_x = ghost_cx - gw // 2 - int(icon_h * 0.92)
    div_h = int(icon_h * 0.96)
    draw.rounded_rectangle(
        [div_x - 1, bar_cy - div_h // 2, div_x + 1, bar_cy + div_h // 2],
        radius=1,
        fill=(140, 146, 162, 225),
    )
    return div_x, ghost_cx


def draw_translucent_bar_faded_left(
    canvas: Image.Image, bar_left: int, bar_right: int, bar_cy: int, bar_h: int, fade_px: int
):
    width = bar_right - bar_left + 1
    height = (bar_h // 2) * 2 + 1
    bar_overlay = Image.new("RGBA", (width, height))
    bdraw = ImageDraw.Draw(bar_overlay)
    bdraw.rounded_rectangle(
        [0, 0, width - 1, height - 1],
        radius=max(12, bar_h // 4),
        fill=(13, 14, 18, 198),
        outline=(84, 88, 104, 155),
        width=1,
    )
    arr = np.asarray(bar_overlay, dtype=np.float32)
    arr[..., 3] *= np.clip(np.arange(width, dtype=np.float32) / fade_px, 0.0, 1.0)
    canvas.alpha_composite(Image.fromarray(arr.astype(np.uint8)), (bar_left, bar_cy - bar_h // 2))
    return canvas


def composite_dissolving_bar_icons(
    canvas: Image.Image,
    div_x: int,
    bar_cy: int,
    icon_h: int,
    inter: Path,
):
    """Draw 6 menu bar icons left of `|` progressively dissolving into 01-rainbow dots."""
    W, H = canvas.size
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    spacing = int(icon_h * 2.18)
    specs = [
        ("sliders", 1.00),
        ("terminal", 0.84),
        ("chat", 0.64),
        ("calendar", 0.44),
        ("bell", 0.28),
        ("cloud", 0.16),
    ]
    for idx, (kind, strength) in enumerate(specs):
        icx = div_x - int(icon_h * 1.75) - idx * spacing
        if icx < W * 0.28:
            continue
        t_hue = idx / max(1, len(specs) - 1)
        pcol = rainbow01_scalar(t_hue)

        if strength >= 0.82:
            color = (240, 242, 248, int(235 * strength))
            draw_app_icon(draw, kind, icx, bar_cy, icon_h, color)
            if kind == "terminal":
                prompt = menu_font(inter, round(icon_h * 0.48), 680)
                draw.text((icx, bar_cy - 1), ">_", anchor="mm", fill=color, font=prompt)
            continue

        box = int(icon_h * 2.1)
        tmp = Image.new("L", (box, box), 0)
        draw_app_icon(ImageDraw.Draw(tmp), kind, box // 2, box // 2, icon_h, 255)
        tarr = (
            np.asarray(tmp.filter(ImageFilter.GaussianBlur(radius=(1.0 - strength) * 1.8)), dtype=np.float32)
            / 255.0
        )

        w_mix = strength**0.85
        col = (
            int(pcol[0] * (1.0 - w_mix) + 250.0 * w_mix),
            int(pcol[1] * (1.0 - w_mix) + 250.0 * w_mix),
            int(pcol[2] * (1.0 - w_mix) + 255.0 * w_mix),
            int(min(255, 115 + 140 * strength)),
        )

        step = max(4, int(icon_h / 6.2))
        for by in range(step // 2, box - step // 2, step):
            for bx in range(step // 2, box - step // 2, step):
                v = float(tarr[by, bx])
                if v > 0.13:
                    rr = max(1, round(v * (step * 0.44 * strength + 0.8)))
                    px0 = icx - box // 2 + bx + int((1.0 - strength) * 6)
                    py0 = bar_cy - box // 2 + by - int((1.0 - strength) * 4)
                    draw.ellipse([px0 - rr, py0 - rr, px0 + rr, py0 + rr], fill=col)

    return Image.alpha_composite(canvas, layer)


def render_mv01_halftone_wave(
    W: int, H: int, inter: Path, *, light: bool = False, ghost: Image.Image | None = None
) -> Image.Image:
    sx = W / 1920.0
    sy = H / 1080.0
    pitch = 16.0 * sx

    bar_cy = int(H * 0.56)
    bar_h = int(82 * sy)
    bar_left = int(W * (0.405 if light else 0.34))
    bar_right = int(W * 0.945)

    ghost_x = W * 0.745
    ghost_y = bar_cy - int(165 * sy)
    background = np.array([246, 247, 252] if light else BG_RGB, dtype=np.float32)

    # Work in strips so only the final image needs a full-size buffer.
    canvas = Image.new("RGBA", (W, H))
    for start in range(0, H, 32):
        yy, xx = np.ogrid[start : min(start + 32, H), 0:W]
        yy, xx = yy.astype(np.float32), xx.astype(np.float32)
        # Measure distance to the nearest point on a 45-degree grid.
        c45 = math.cos(math.pi / 4.0)
        s45 = math.sin(math.pi / 4.0)
        u = (xx * c45 + yy * s45) / pitch
        v = (-xx * s45 + yy * c45) / pitch
        uc, vc = np.round(u), np.round(v)
        cx_dot = (uc * c45 - vc * s45) * pitch
        cy_dot = (uc * s45 + vc * c45) * pitch
        dist = np.sqrt((xx - cx_dot) ** 2 + (yy - cy_dot) ** 2)

        # Bend the wave from the fading menu bar into the offset shadow.
        left_gate = np.clip((cx_dot - W * 0.31) / (W * 0.13), 0.0, 1.0)
        arc_y = bar_cy - (130.0 * sy) * np.clip((cx_dot - W * 0.48) / (W * 0.32), 0.0, 1.0) ** 1.4
        wave_mod = 0.52 + 0.42 * np.sin(
            (cx_dot - W * 0.35) / (140.0 * sx) + np.cos(cy_dot / (185.0 * sy)) * 1.25
        )
        band = np.exp(-(((cy_dot - arc_y) / (270.0 * sy)) ** 2)) * np.exp(
            -(((cx_dot - W * 0.67) / (460.0 * sx)) ** 2)
        )
        ghost_pull = 0.72 * np.exp(
            -(
                ((cx_dot - (ghost_x + 28 * sx)) / (210.0 * sx)) ** 2
                + ((cy_dot - (ghost_y + 38 * sy)) / (200.0 * sy)) ** 2
            )
        )
        amp = left_gate * np.clip(np.maximum(band * wave_mod * 0.92, ghost_pull * 0.78), 0.0, 1.0)

        radius = np.where(amp > 0.08, amp * (0.44 * pitch), 0.0)
        alpha = np.clip((radius - dist) / 1.1 + 0.5, 0.0, 1.0)

        # Sweep across all four stops of the 01 palette.
        t_hue = (cx_dot - W * 0.44) / (W * 0.42) * 0.72 + (cy_dot - H * 0.24) / (H * 0.56) * 0.36
        col = rainbow01_field(t_hue)
        if light:
            # Build density with more ink on pale paper, more light on dark paper.
            col = 255 - (255 - col) * (1 + amp[..., None])
        else:
            col *= np.clip(0.42 + 0.64 * amp, 0.38, 1.0)[..., None]
        out = background * (1.0 - alpha[..., None]) + col * alpha[..., None]
        canvas.paste(Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)), (0, start))

    canvas = draw_translucent_bar_faded_left(canvas, bar_left, bar_right, bar_cy, bar_h, int(340 * sx))
    icon_h = max(22, int(38 * sy))
    div_x, _ = draw_menubar_right_01(canvas, bar_cy, bar_right, icon_h, inter)
    canvas = composite_dissolving_bar_icons(canvas, div_x, bar_cy, icon_h, inter)

    hero_ghost = ghost if ghost is not None else extract_01_ghost_rgba(int(236 * sy))
    hgw, hgh = hero_ghost.size
    canvas.alpha_composite(hero_ghost, (int(ghost_x - hgw // 2), int(ghost_y - hgh // 2)))

    return canvas.convert("RGB")


def place_lockup(canvas: Image.Image, *, download: bool, offset_y: int = 0):
    """Share the supplied wordmark and exact layout with the type studies."""
    im = canvas.convert("RGBA")
    draw = ImageDraw.Draw(im)
    scale = im.width / 1920

    x = round(104 * scale)
    top = (im.height - round((500 if download else 381) * scale)) // 2
    top += round(offset_y * scale)
    logo = extract_01_lockup_rgba(round(300 * scale))
    im.alpha_composite(logo, (x, top))
    if download:
        y = top + 449
        draw.rounded_rectangle((x, y, x + 318, y + 68), radius=34, fill="white")
    return im, x, top, scale


def add_copy(canvas: Image.Image, archivo: Path, *, download: bool = False) -> Image.Image:
    """Use study 06 from the second round, including its two-line alignment."""
    # Raise the shorter block so the wide first line clears the faded menu bar.
    layer, x, top, scale = place_lockup(
        Image.new("RGBA", canvas.size), download=download, offset_y=0 if download else -16
    )

    def ink(text: str, setting: Setting, width: int):
        return text_mask(archivo, text, setting, scale, variations={b"Width": width})

    lines = [ink(text, Setting(98, 750, -0.055), 125) for text in ("Hide menu", "bar icons.")]
    leading = round(94 * scale)
    y = top + round(228 * scale) - (lines[0].height + leading) // 2
    for i, line in enumerate(lines):
        layer.paste("white", (x, y + i * leading), line)
    sub = ink("Bring them back with a click.", Setting(37, 470, -0.012), 110)
    layer.paste("#A6ADBE", (x, top + round(354 * scale)), sub)
    if download:
        button = ink("Download for macOS", Setting(25, 660, -0.012), 105)
        layer.paste("#08080A", (x + (318 - button.width) // 2, top + 449 + (68 - button.height) // 2), button)
    return Image.alpha_composite(canvas.convert("RGBA"), layer).convert("RGB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inter", type=Path, nargs="?", help="Optional local Inter variable font (opsz, wght)")
    parser.add_argument("--cache", type=Path, default=Path.home() / ".cache/obake/mv-01" / REVISION)
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    inter = args.inter or font_path(args.cache, "Inter")
    archivo = font_path(args.cache, "Archivo")
    hero = render_mv01_halftone_wave(1920, 1080, inter)
    hero.save(OUT / "hero-1920x1080.png", optimize=True)
    add_copy(hero, archivo).save(OUT / "readme-1920x1080.png", optimize=True)
    add_copy(hero, archivo, download=True).save(OUT / "hero-1920x1080-copy.png", optimize=True)
    card = render_mv01_halftone_wave(1200, 630, inter)
    add_copy(card, archivo).save(OUT / "ogp-1200x630.png", optimize=True)
