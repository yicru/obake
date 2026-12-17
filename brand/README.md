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

The menu bar templates use the same silhouette and 12-unit offset as the logo. On their 174-unit canvas the shadow sits 1.24 pt to the right and below the ghost at 35% opacity. Subtracting the entire ghost from the shadow keeps the expanded eyes and the space inside the folded outline clear.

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
- [Original 16:9 hero](mv-01/readme-1920x1080.png) appears in the Japanese README.
- [English README artwork](mv-01/readme) includes a shorter hero for each theme and an illustrated menu bar demo.
- [Landing page mockup](mv-01/hero-1920x1080-copy.png) shows the proposed “Download for macOS” button. The preview currently builds from source.
- [Social card](mv-01/ogp-1200x630.png) uses a separate 1200 × 630 layout.

### Typography

The headline matches **[06 · Archivo](mv-01/fonts-compare/round-2/02-wide.png)** from the [24 layout studies](mv-01/fonts-compare/round-2/README.md). The [first eight studies](mv-01/fonts-compare/README.md) are also available. The final artwork uses Archivo for the subheading and download button as well. The obake wordmark comes from the original lockup.

| Archivo setting at 1920 × 1080 | Size | Width (`wdth`) | Weight (`wght`) | Tracking |
| --- | --- | --- | --- | --- |
| Headline, two lines with 94 px leading | 98 px | 125 | 750 | −0.055 em |
| Subheading | 37 px | 110 | 470 | −0.012 em |
| Download button | 25 px | 105 | 660 | −0.012 em |

The social card scales the text and line spacing to 62.5%. The original 16:9 README hero and social card omit the button and raise the text block to leave room for the first line above the menu bar. In those layouts only the clock and the terminal prompt use Inter. The clock uses tabular figures.

Both variable fonts come from Google Fonts under the SIL Open Font License 1.1. The PNGs contain rendered lettering. The generator caches the fonts locally and checks each SHA-256 digest before use.

| Source | Copyright and license |
| --- | --- |
| [Archivo by Omnibus-Type](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/archivo/Archivo%5Bwdth%2Cwght%5D.ttf) | [Archivo OFL 1.1](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/archivo/OFL.txt) |
| [Inter by Rasmus Andersson](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf) | [Inter OFL 1.1](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/inter/OFL.txt) |

### Regenerate MV-01

From the repository root, run the following command with [uv](https://docs.astral.sh/uv/). Pillow needs libraqm support for the clock. The first run downloads the two pinned fonts to `~/.cache/obake/mv-01/` under their source revision. Pass `--cache PATH` to choose a different directory.

```sh
PYTHONDONTWRITEBYTECODE=1 uv run --no-project --script brand/generate_mv01.py
```

### English README

With Cairo installed, run this command from the repository root. It uses the same font cache, accepts the same `--cache PATH` option and writes only to [mv-01/readme](mv-01/readme).

```sh
PYTHONDONTWRITEBYTECODE=1 uv run --no-project --script brand/generate_readme.py
```

The [README generator](generate_readme.py) crops the MV-01 wave to 1920 × 720. Both themes use the original [lockup](lockup.svg) and [mark](mark.svg) with a flat lavender shadow. The headline uses Archivo at 112 px, width 125, weight 750 and −0.055 em tracking. The supporting line, badges and menu bar use Inter. The CI badge links to the workflow and shows no live status.

The [animation](mv-01/readme/toggle.gif) illustrates two clicks using the [solid](menubar-normal.svg) and [outlined](menubar-folded.svg) menu bar templates. The README requests a [still frame](mv-01/readme/toggle.png) when the reader prefers reduced motion.
