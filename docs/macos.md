# MacBook Pro で区切りの幅を検証する

macOS 26.x、Apple Silicon、ログイン中のデスクトップで行う。最初の問いは「通常のメニューバーで、右側の操作を残したまま左側だけが退避し、元の並びに戻るか」。この実験ではログイン時起動を登録しない。プライバシー権限も付与しない。

## 1. 準備とビルド

リポジトリを Mac のローカルディスクに置き、ルートで Terminal を開く。現段階では GitHub リポジトリの作成は不要。

1. [Command Line Tools for Xcode](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) が未導入なら `xcode-select --install` でインストールする。macOS 26 SDK を含む Xcode 26 系などを導入済みなら追加インストールは不要。
2. [rustup](https://rustup.rs/) で Rust stable を用意する。ワークスペースは Rust 2024 edition を使用する。
3. 次の順で SDK と CPU を確認し、テストしてからビルドする。

```sh
sw_vers
uname -m
xcode-select -p
xcrun --sdk macosx --show-sdk-version
xcrun --sdk macosx --find clang
rustc --version
rustup target add aarch64-apple-darwin
cargo check --workspace --locked
cargo test --workspace --locked
cargo build --target aarch64-apple-darwin --locked
```

`uname -m` は `arm64` を想定。Rosetta の Terminal を使っている場合はネイティブで開き直す。Intel Mac は今回の確認範囲外。上記でできるのはデバッグ実行ファイルで、署名・公証した配布用 .app や App Sandbox の動作確認には使えない。

## 2. 試験の進め方

初回は他のメニューバー管理アプリを終了し、外部ディスプレイを外す。システム設定でメニューバーを常時表示にし、フルスクリーンを解除する。項目数を減らし、通常幅では左右の対象が両方見える条件から始める。

```sh
./target/aarch64-apple-darwin/debug/menubar-manager
```

1. 画面右上に `MB` と `|` が出ることを確認する。Dock に常駐アイコンは出さない想定。項目がない場合は、システム設定の「メニューバー」で表示が許可されているか、前面アプリのメニューが長すぎないかを確認する。
2. ⌘ を押しながら移動できる項目をドラッグし、左から「試験用の項目」「`|`」「残したい項目」「`MB`」に並べる。重要な状態表示や動かせないシステム項目は試験に使わない。生成順と画面の順序が一致するとは限らない。
3. `MB` →「区切りを一時的に広げる」を選び、メニューを閉じる。左側の対象が隠れるか、右側の項目と `MB` が押せるかを確認する。幅の要求値は 8,192 pt。画面から消えた項目と試験前の並びを記録する。
4. 最初はそのまま約 10 秒待つ。次は `MB` →「区切りを戻す」を選ぶ。どちらでも元の順序・クリック動作が戻るか確認する。操作直後に再度試し、前回のタイマーで早く戻らないかも確認する。
5. `MB` →「終了」を選ぶ。自作の 2 項目だけが消え、他の項目が復帰することを確認する。手で変えた順序は必要に応じて手で戻す。

**復旧方法**　`MB` が消えたらメニューを閉じ、ドラッグも終えてタイマーを待つ。メニュー操作中やスリープ中は発火が遅れ得る。戻らなければ実行元の Terminal で Control-C を押す。必要ならアクティビティモニタから `menubar-manager` だけを終了する。幅を戻しても元々収まらなかった項目はノッチや前面アプリのメニューに隠れたままになり得る。

## 3. 記録する条件と合否

| 試験 | 確認内容 |
| --- | --- |
| 内蔵ディスプレイ、標準解像度 | 10 往復。左だけが隠れ、右は操作でき、通常幅に戻すと毎回復帰する |
| ノッチ付近・表示倍率変更・メニューの長いアプリ | 元々見えない項目を区別し、展開時の幅不足とボタン消失を記録する |
| 外部画面の抜き差し、主画面の切替 | 画面ごとの並びと復帰を確認する。幅を広げたまま抜いたときも確認 |
| 自動非表示・全画面・Spaces・スリープ復帰 | 操作不能、遅延、空白の残留を確認する |
| 並びを逆にした場合、途中終了、再起動 | `MB` が隠れても自動復帰するか、再起動後は通常幅か、保存名で並びが復元されるかを確認 |
| 権限を付けていない状態 | アクセシビリティ・入力監視・画面収録の要求が出ない。出た場合は許可せず、要求元と操作を記録する |

記録には OS のビルド番号、CPU、SDK、Rust 版、ディスプレイ構成・倍率、前面アプリ、操作と経過秒、期待と実際の差を含める。個人情報を含む画面の共有は不要。[B に進む条件](design.md)を満たさなければ、再現条件を絞って幅と復旧方法を再評価する。

## 4. 将来の .app と権限確認

以下は該当機能を実装した段階の手順。今回の検証バイナリのために Terminal 全体に権限を与えない。

- **共通**　Bundle ID と署名を安定させた .app を Applications に置く。常駐用の `LSUIElement` と [Accessory](https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory) の挙動を検証する。ビルドや署名が変わった場合は、同じアプリとして許可が維持されるか再確認する。
- **ログイン項目（B）**　アプリ内でオンにして [SMAppService.status](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.property) を読む。承認待ちなら「システム設定 → 一般 → ログイン項目と機能拡張」で対象を確認する。ログアウト・再ログインで 1 個だけ起動し、オフにすると起動しないことを確認する。
- **他アプリの操作（C）**　対象機能を選んだ時点で目的を説明し「システム設定 → プライバシーとセキュリティ → アクセシビリティ」で対象 .app のみを追加・許可する。拒否したときは手動切替を維持する。通常のホットキー登録に失敗したときも入力監視の許可で代用しない。
- **画像取得（C の任意機能）**　「システム設定 → プライバシーとセキュリティ → 画面収録とシステムオーディオ録音」（英語表記は Screen & System Audio Recording、OS 版で表記差あり）で対象 .app だけを許可する。OS が求めたら終了して開き直す。拒否・撤回時に画像なしで続行できることも確認する。
- **配布前**　[署名・公証・Sandbox の判断](research.md)に従い、開発環境以外の Mac で新規起動を確認する。

## 5. GitHub Actions 案（リポジトリ作成後）

現時点ではワークフローを作らない。GitHub リポジトリ作成後に [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) のラベル・CPU・利用料金を再確認し、PR と main への反映時に以下を実行する。

| ジョブ | 設定案 |
| --- | --- |
| Linux | `ubuntu-latest` で `cargo fmt --all -- --check`、`cargo clippy --workspace --all-targets --locked -- -D warnings`、`cargo test --workspace --locked` |
| macOS | ARM64 の `macos-26` を明示し、上記の SDK 確認、`cargo check`、`cargo test`、`cargo build --target aarch64-apple-darwin --locked` と Clippy を実行。ログに OS・SDK・アーキテクチャを残す |

両方ともリポジトリは読み取りのみ。署名鍵や公証の資格情報を PR の検査に渡さない。CI が検査できるのはコンパイル・リンクと自動テストまで。GUI の表示順、ノッチ、権限ダイアログ、物理的な画面切替は実機の手動試験に残す。
