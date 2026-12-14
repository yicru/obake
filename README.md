# menubar-manager（仮名）

Mac のメニューバーで、よく使う項目だけを残し、残りを必要なときに呼び戻す Rust アプリを目指しています。

**現在は macOS 26 向けの実験段階です。** 利用者が ⌘ ドラッグで並べた項目の間に区切りを置き、自分の区切り幅を広げると左側だけを隠せるか調べます。Apple が保証するのは自分の項目の幅を指定できることまでです。Mac でのビルドと表示・復帰の確認はまだです。

## 試す

Rust stable（2024 edition 対応）を用意し、ワークスペースのルートで実行します。

```sh
cargo check --locked
cargo test --locked
```

- **Linux** では [menubar-core](crates/menubar-core/src/lib.rs) の状態遷移をテストできます。手動の復帰、期限での復帰、再試行時に古いタイマーを無視する処理が対象です。実行ファイルは案内を出して終了します。
- **Mac** では [ビルドと試験手順](docs/macos.md) に沿って進めてください。[AppKit の実験コード](crates/menubar-manager/src/macos.rs) は `MB` メニューから区切り `|` を一時的に広げ、再操作または約 10 秒後に通常幅へ戻します。アクセシビリティ・画面収録の許可は求めません。

Linux から Mac 専用部分の型も検査できます。次の検査は通過していますが、AppKit とのリンクや実行には Mac が必要です。

```sh
rustup target add aarch64-apple-darwin
cargo check --workspace --all-targets --target aarch64-apple-darwin --locked
```

## 次に決めること

1. [MacBook Pro での試験](docs/macos.md)で、操作ボタンを残したまま隠せるか、元の並びに戻るかを確認します。
2. [MVP 3 案と構成](docs/design.md)から初版の範囲を選びます。推奨は B の手動配置、クリックとホットキーでの切替、任意のログイン時起動です。これらの日常利用向け機能は未実装です。
3. [比較調査・権限・配布・ライセンス](docs/research.md)を踏まえて、ノッチ用の別バーや項目検索を追加するか判断します。

製品名、配布方法、対応 OS の範囲は未確定です。
