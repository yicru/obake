# obake

[English](README.md)

**メニューバーで、いつも使うものを右に。** 左の項目はお化けの印をクリックして畳み、もう一度クリックして呼び戻します。Apple Silicon の macOS 26 向けに SwiftUI と AppKit で作った検証版です。アプリの既定言語は英語で、日本語環境では日本語で表示します。

![obake の印とメニューバーを囲む網点の波](brand/mv-01/readme-1920x1080.png)

## Mac で試す

### [ダウンロード](https://github.com/yicru/obake/releases/latest)

初回リリースの公開後は `obake-<バージョン>-arm64.zip` を展開し、旧版を終了してから obake.app を「アプリケーション」に移して開きます。右クリックの「アップデートを確認…」から最新版を確認できます。設定で自動確認をオンにすると Sparkle が GitHub に定期的に問い合わせます。既定はオフです。

### ソースからビルド

Apple Silicon Mac に Command Line Tools 26.5 以降を用意し、リポジトリのルートで実行します。Xcode 本体は不要です。未導入なら `xcode-select --install` でインストールできます。旧版と他のメニューバー管理アプリは先に終了してください。

```sh
swift test
./scripts/build-app-clt.sh
open build/obake.app
```

CLT での初回試験時に Sparkle、Swift Testing、SwiftSyntax をダウンロードします。[ビルドスクリプト](scripts/build-app-clt.sh) は arm64 の Release 版にアドホック署名し、画像と英語・日本語リソースの読み込みを確認します。署名・公証と更新の手順は[リリース手順](docs/release.md)を参照してください。

1. **並べる**　⌘ を押しながら、動かせる項目をひとつ縦線の左へドラッグします。左から「隠す項目 → 縦線 → 残す項目 → お化けの印」の順です。
2. **一度試す**　初回案内で「切り替えを試す」を押し、左の項目がどう変わるか見ます。印が塗りなら通常幅、中抜きなら折りたたみ中です。
3. **戻す**　「通常幅に戻して完了」を押します。日常はクリックまたは **⌃⌥⌘M**（Control + Option + Command + M）で切り替えます。時間で自動的に戻ることはありません。

右クリックか Control＋クリックで「通常幅に戻す」「設定…」「並べ方を見る…」「アイコンが見えないとき…」「アップデートを確認…」「終了」を開けます。初回案内は「あとで」を選んでも再開できます。

## 印が見えないとき

**Finder で起動中の同じ obake.app をもう一度開きます。** 区切りを通常幅に戻して設定を開きます。「通常幅に戻す」は何度押しても安全です。設定から終了もできます。

通常幅でも場所が足りなければ、Finder を前面にする、表示領域を広げる、外部画面で縦線と印を ⌘ ドラッグして右へ寄せる、の順で試してください。obake が変更するのは自分の区切り幅だけです。ノッチの裏の項目は自動で移動できません。アクセシビリティ、画面収録、入力監視の許可は求めません。

## 設定と制限

- **ショートカット**　修飾キーと英字を選び「適用」を押します。「初期値に戻す」は候補を既定値に戻します。登録エラーなら元のキーを維持します。登録に成功しても他のアプリと重複する場合があるので、両方で試してください。
- **ログイン時に起動**　任意です。obake.app を「アプリケーション」に置いてから設定でオンにします。承認待ちならシステム設定で許可します。旧版の検証用署名では状態を取得できない例がありました。手動起動は引き続き使えます。
- **旧版からの移行**　旧版でログイン時起動をオフにして終了してください。初回だけ旧 Bundle ID のキー設定・案内の既読状態・保存済みの配置をコピーします。「一般 → ログイン項目と機能拡張」に旧版が残っていれば削除し、必要なら新版で再登録してください。

## 開発と検証

- [Mac 実機試験と CI](docs/macos.md)　Swift 版の画面とログイン動作は実機試験待ちです。上の画像はイメージです。[印の2状態とアプリアイコンの見本](brand/README.md)もあります。
- メイン画像の見出しと説明文には Google Fonts の [Archivo](https://fonts.google.com/specimen/Archivo) を使っています。[SIL Open Font License 1.1](https://github.com/google/fonts/blob/97b86ff6f36da243cc5de16185f9e82eebec2970/ofl/archivo/OFL.txt) で配布されています。[組版と入手元](brand/README.md#typography)も参照してください。
- [構成と復旧条件](docs/design.md) ／ [機能比較・権限・配布](docs/research.md)
- 比較用に [Xcode プロジェクト](macos/obake.xcodeproj) と共有 Scheme `obake` も残しています。
- [MenuBarCore](Sources/MenuBarCore) は外部依存のない Swift Package です。Linux でも Swift 6.0 以降の `swift test` で確認できます。
- [旧 Rust 版](crates) は比較用に残しています。比較元は `de87550`。テストは `cargo test --workspace --locked`、旧版のビルドと実測は[旧試験記録](docs/legacy-rust.md)を参照してください。

## ライセンス

obake には [MIT ライセンス](LICENSE) を適用しています。
