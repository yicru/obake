# obake artwork

![The obake lockup, two marks, both menu bar states on light and dark backgrounds, and the app icon](preview.png)

The ghost has a circular crown, two matching oval eyes and a straight hem. The geometry follows concept 04 from `e5bfaf4` in `docs/brand-gemini-v4/02-offset-prism/`. The lowercase wordmark uses outlines, so it needs no installed font.

| Master | Use |
| --- | --- |
| [mark.svg](mark.svg) and [mark-flat.svg](mark-flat.svg) | White ghost on a dark background, with or without the offset shadow |
| [lockup.svg](lockup.svg) | Ghost and lowercase obake on a transparent background |
| [menubar-normal.svg](menubar-normal.svg) and [menubar-folded.svg](menubar-folded.svg) | Solid when expanded and outlined when collapsed. Both are 18 × 18 pt with two eyes. The outline is about 1.5 pt wide. |
| [icon.svg](icon.svg) | Square app icon with separate background and foreground groups. macOS handles the corners and surface finish. |

The background and eyes use **#08080A**. The ghost and lettering use **#FFFFFF**. One shadow sits 12 units to the right and 12 units below the ghost in a 142 × 154 view box. A linear gradient runs from (38, 90) to (103, 147) with no blur.

| Position | 0% | 27% | 49% | 74% | 100% |
| --- | --- | --- | --- | --- | --- |
| sRGB | `#9CFBDF` | `#9BE4FF` | `#C0AFFF` | `#FFADD8` | `#FFE4A5` |

## App assets

All app sizes use flat artwork. The `fill` on `id="icon-shadow"` in [icon.svg](icon.svg) controls the app icon’s shadow independently of the other artwork. The [asset catalog](../macos/obake/Assets.xcassets) contains 1× and 2× PNGs for 16, 32, 128, 256 and 512 pt app icons. Both menu bar states use 18 and 36 px masks with transparency. AppKit tints the masks through `NSImage.isTemplate`.

Xcode compiles the catalog. The [Command Line Tools build](../scripts/build-app-clt.sh) uses the same PNGs to create an ICNS file and two pairs of template images. Neither build requires Python.

To regenerate the app images, preview sheet and [alternate halftone lockup](lockup-halftone.png), install Cairo and run the following from the repository root.

```sh
uv run --no-project --with cairosvg==2.9.1 --with pillow==13.0.0 python brand/render.py
uv run --no-project --with cairosvg==2.9.1 --with pillow==13.0.0 python brand/generate_dither_assets.py
```

## MV-01 · 45° halftone wave

![obake above a wave of dots with the line “Hide menu bar icons. Bring them back with a click.”](mv-01/ogp-1200x630.png)

The [generator](generate_mv01.py) adapts MV-01 from `78bbb3f` in `docs/brand-mv-01/scripts/generate_mv01.py`. The [source images](mv-01/sources) come from the same commit’s `docs/brand-shadow-variants/patterns/01-rainbow-current-*.png`. The wave uses a 45° grid of circular dots and four colors, in order from lavender to pink.

| Position | 0% | 34% | 68% | 100% |
| --- | --- | --- | --- | --- |
| sRGB | `#C4A1FF` | `#8BE4FF` | `#9BF6D1` | `#FFC2D9` |

- [Clean hero](mv-01/hero-1920x1080.png) leaves space for live text.
- [README hero](mv-01/readme-1920x1080.png) includes the English headline and subheading.
- [Landing page mockup](mv-01/hero-1920x1080-copy.png) shows the proposed “Download for macOS” button. The preview currently builds from source.
- [Social card](mv-01/ogp-1200x630.png) uses a separate 1200 × 630 layout.

[Compare 24 headline treatments in seven styles](mv-01/fonts-compare/round-2/README.md) or [review the first eight families](mv-01/fonts-compare/README.md). Both studies link to the font sources and licenses. The current artwork keeps Inter for the English copy. The clock uses Inter with tabular figures, and the terminal prompt also uses Inter.

To rebuild the main artwork, run these commands at the repository root. Pillow needs libraqm support to render the clock.

```sh
curl -fL 'https://raw.githubusercontent.com/google/fonts/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf' -o /tmp/obake-inter.ttf
uv run --no-project --with numpy==2.5.5 --with pillow==13.0.0 python brand/generate_mv01.py /tmp/obake-inter.ttf
```
