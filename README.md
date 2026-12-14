# menubar-manager（仮名）

よく使うメニューバー項目を残し、ほかの項目をクリックやショートカットで呼び戻す macOS 26 向けの Rust アプリです。起動直後は必ず通常幅です。左側の項目を隠す仕組みは M1 Max の内蔵画面で試験済みです。日常利用版（B 案）の実機試験はこれからです。

## Mac で試す

Apple Silicon Mac で Xcode Command Line Tools と Rust stable を用意し、リポジトリのルートで実行します。ローカル検証用の .app を作成します。公証済みの配布版はまだありません。

```sh
rustup target add aarch64-apple-darwin
./scripts/build-app.sh
open "target/Menubar Manager.app"
```

1. 初回の案内を確認し、⌘ を押しながら移動できる項目をドラッグします。左から **隠す項目 → `|` → 残す項目 → `MB`** の順に並べます。
2. `MB` を左クリックするか **⌃⌥⌘M**（Control + Option + Command + M）を押すと、区切りの左側の表示を切り替えます。10 秒で戻る実験用タイマーは廃止しました。
3. `MB` を右クリックすると「再表示」「設定…」「終了」が使えます。「設定…」でも通常幅に戻ります。設定画面では修飾キーと英字を選び「適用」を押します。競合時は元のショートカットを残します。
4. ログイン時起動は任意です。使う場合は先にアプリを終了し、.app を「アプリケーション」に置いてから開いてください。設定画面でオンにして、承認待ちなら macOS のシステム設定で許可します。

## MB が見えないとき

**Finder で起動中の同じ .app をもう一度開いてください。** 通常幅に戻して設定画面を開きます。ショートカットでの切替や、設定画面からの終了も可能です。

新しい項目は左端に置かれ、ノッチの陰に入ることがあります。通常幅に戻しても空きが足りない場合は、前面アプリを Finder に切り替える、表示領域を広げる、外部画面で `MB` と `|` を ⌘ ドラッグで右へ寄せる方法を試してください。OS が画面内の表示を保証しないため、ノッチの裏の項目を自動で救出する機能はありません。

## 開発

```sh
cargo check --workspace --locked
cargo test --workspace --locked
cargo clippy --workspace --all-targets --locked -- -D warnings
```

Linux では [menubar-core](crates/menubar-core/src/lib.rs) のテストを実行できます。[macOS 連携](crates/menubar-manager/src/macos.rs)の型検査は上記の Rust ターゲットを追加して `cargo check --workspace --all-targets --target aarch64-apple-darwin --locked` で行います。

- [実機試験表と CI](docs/macos.md)
- [B 案の設計と復旧方法の比較](docs/design.md)
- [製品比較・権限・配布・ライセンス](docs/research.md)

他アプリの自動移動・画面取得・非公開 API は使いません。アクセシビリティ、入力監視、画面収録の許可は求めません。
