# obake のブランド素材

![上段がロゴ、下段は左からマーク2種、印の明暗と2状態、アプリアイコン](preview.png)

Gemini v4 の #04「ずらしホロ影＋直線裾」（`e5bfaf4:docs/brand-gemini-v4/02-offset-prism/`）を基に、選定した小文字のロゴの比率に合わせて描き直しました。頭は円弧、目は傾けた同寸の楕円、裾は水平です。書体に依存しないよう、文字もパスにしています。

| SVG 原稿 | 使い方 |
| --- | --- |
| [mark.svg](mark.svg) ／ [mark-flat.svg](mark-flat.svg) | 暗い背景に載せる白いマーク。ホロ影あり／なし |
| [lockup.svg](lockup.svg) | お化けと小文字の obake。背景は透明 |
| [menubar-normal.svg](menubar-normal.svg) ／ [menubar-folded.svg](menubar-folded.svg) | 通常幅は塗り、折りたたみ中は輪郭。2つの目はどちらにも残す。18 × 18 pt、輪郭は約 1.5 pt |
| [icon.svg](icon.svg) | macOS 用の正方形。黒の背景と前景グループを分離。角丸と光沢を描き込まない |

地と目は **#08080A**、本体と文字は **#FFFFFF**。ホロ影は本体を 142 × 154 の座標上で右に 12、下に 12 ずらした一層です。ぼかしなしの線形グラデーションを (38, 90) から (103, 147) に向けています。

| 位置 | 0% | 27% | 49% | 74% | 100% |
| --- | --- | --- | --- | --- | --- |
| sRGB | `#9CFBDF` | `#9BE4FF` | `#C0AFFF` | `#FFADD8` | `#FFE4A5` |

## README と配布ページ用の画像

[ヒーロー画像](hero.png)（1920 × 1080）と[網点のロゴ](lockup-halftone.png)（1200 × 480）は、`5174918` の `docs/brand-gemini-dither` にあるウェーブ 02 とロゴ 04 を基にしたものです。網点の間隔と半径を調整し、波と影の格子を 45° にそろえました。白い本体と文字には SVG 原稿を使っています。[メニューバーの図](hero-bar.svg)はヒーロー用のイラストです。

![網点のウェーブとロゴ](hero.png)

## アプリへの反映

アプリアイコンとメニューバーの印は全サイズでディザなしです。アイコンの影色は [icon.svg](icon.svg) の `id="icon-shadow"` の `fill` だけで指定します。`url(#prism)` を単色の色コードに置き換えて再生成すると、アプリの全サイズと見本に反映されます。ロゴやヒーロー画像の影色は独立しています。


[Asset Catalog](../macos/obake/Assets.xcassets) に PNG を収録しています。AppIcon は 16、32、128、256、512 pt を各 1x・2x、印は 18 px と 36 px です。印は透明地に黒いマスク。テンプレート指定と `NSImage.isTemplate` で明るさと選択色を OS に任せます。

SVG を変更したらリポジトリのルートで以下を実行し、見本と各サイズの差分を確認します。Python と Cairo を使うのは画像の再生成時だけです。

```sh
uv run --no-project --with cairosvg==2.9.1 --with pillow==13.0.0 python brand/render.py
uv run --no-project --with cairosvg==2.9.1 --with pillow==13.0.0 python brand/generate_dither_assets.py
```
