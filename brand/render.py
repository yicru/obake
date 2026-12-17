"""Render the AppIcon set and both template image sets from the SVG masters."""
import json
from io import BytesIO
from pathlib import Path

import cairosvg
from PIL import Image

brand = Path(__file__).resolve().parent
catalog = brand.parent / "macos/obake/Assets.xcassets"


def write_catalog(folder, **properties):
    contents = {"info": {"author": "xcode", "version": 1}, **properties}
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def render(name, pixels):
    # Downsample from 4x so that even the 16 px AppIcon retains a smooth edge.
    source = (brand / f"{name}.svg").read_bytes()
    png = cairosvg.svg2png(bytestring=source, output_width=pixels * 4, output_height=pixels * 4)
    # Average coverage for template masks. Lanczos rings into clear cutouts
    # and the transparent margin around the translucent shadow.
    resampling = Image.Resampling.BOX if name.startswith("menubar-") else Image.Resampling.LANCZOS
    return Image.open(BytesIO(png)).resize((pixels, pixels), resampling)


write_catalog(catalog)
for name in ("icon", "menubar-normal", "menubar-folded"):
    app_icon = name == "icon"
    folder = catalog / ("AppIcon.appiconset" if app_icon else name + ".imageset")
    folder.mkdir(exist_ok=True)
    images = []
    for size in ([16, 32, 128, 256, 512] if app_icon else [18]):
        for scale in (1, 2):
            filename = f"{name}-{size}@{scale}x.png"
            render(name, size * scale).save(folder / filename)
            entry = {"idiom": "mac", "scale": f"{scale}x", "filename": filename}
            if app_icon:
                entry["size"] = f"{size}x{size}"
            images.append(entry)
    options = {} if app_icon else {"properties": {"template-rendering-intent": "template"}}
    write_catalog(folder, images=images, **options)


# Dark header, then the masters, light/dark template examples and the square icon.
def paste_svg(canvas, name, width, x, y, *, invert=False):
    source = (brand / f"{name}.svg").read_bytes()
    img = Image.open(BytesIO(cairosvg.svg2png(bytestring=source, output_width=width))).convert("RGBA")
    if invert:
        alpha = img.getchannel("A")
        img = Image.new("RGBA", img.size, "white")
        img.putalpha(alpha)
    canvas.paste(img, (x, y), img)


preview = Image.new("RGB", (1440, 752), "#08080a")
paste_svg(preview, "lockup", 784, 328, 86)
preview.paste("#343439", (0, 399, 1440, 401))
preview.paste("#343439", (514, 400, 516, 752))
preview.paste("#343439", (1028, 400, 1030, 752))
paste_svg(preview, "mark", 142, 75, 499)
paste_svg(preview, "mark-flat", 142, 304, 499)
preview.paste("#252529", (516, 401, 1028, 576))
preview.paste("#f6f6fa", (516, 576, 1028, 752))
for i, name in enumerate(("menubar-normal", "menubar-folded")):
    paste_svg(preview, name, 72, 620 + 232 * i, 452, invert=True)
    paste_svg(preview, name, 72, 620 + 232 * i, 628)
paste_svg(preview, "icon", 352, 1059, 400)
preview.save(brand / "preview.png")
