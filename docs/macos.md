# MacBook Pro での動作確認

対象は Apple Silicon の macOS 26.x。デスクトップにログインした状態で行う。第 3 節は Mac 実機担当による B 版の報告。初期実験とは幅、タイマー、操作方法が異なる。

## 1. 先行実験の記録

Mac 実機担当からの報告。初期版 `9d003e5`、M1 Max、macOS 26.6.2、SDK 26.5、rustc 1.100.1 で check、3 テスト、Apple Silicon ビルドが成功。内蔵画面で 8,192 pt の要求が 5,002 pt に制限され、左の項目だけが隠れた。右側はクリックでき、約 10〜11 秒で通常の 26 pt に戻った。手動の復帰、再試行、Finder 前面、10 往復、終了時の復帰も成功。アクセシビリティ・入力監視・画面収録の許可要求はなく、TCC ログにも記録なし。

項目が多いと新規追加された MB と区切りがノッチの陰に隠れた。通常幅でも収まらないケースがある。この時点では、保存した並びの復元、外部画面、スリープ、全画面、Spaces は未確認だった。

## 2. B 版を用意する

1. 未導入なら `xcode-select --install` で [Command Line Tools for Xcode](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) を入れる。macOS 26 SDK を含む Xcode でも可。[Rust stable](https://rustup.rs/) を用意する。
2. 他のメニューバー管理アプリと本アプリの旧版を終了する。最初は内蔵画面・常時表示・Finder 前面で試す。
3. リポジトリのルートで実行する。`uname -m` は `arm64` を想定。

```sh
sw_vers
uname -m
xcode-select -p
xcrun --sdk macosx --show-sdk-version
rustc --version
rustup target add aarch64-apple-darwin
cargo check --workspace --all-targets --locked
cargo test --workspace --locked
cargo clippy --workspace --all-targets --locked -- -D warnings
./scripts/build-app.sh
```

[スクリプト](../scripts/build-app.sh)は `cargo build --target aarch64-apple-darwin` を実行し、[Info.plist](../macos/Info.plist) を組み込んで `target/Menubar Manager.app` にアドホック署名する。証明書や配布用の秘密情報は不要。ログイン項目の状態が取得できない場合は第 3 節の条件を参照。

ログイン試験を含める場合は Finder で .app を「アプリケーション」に配置する。既存版と混在させず、以降は同じ場所の .app を使う。ビルドだけを試す場合は `open "target/Menubar Manager.app"` でもよい。`cargo run` による単体起動は設定画面を毎回開き、ログイン登録を無効化する。

### 起動修正の再確認

起動中の旧版を終了し、手元修正なしの最新コミットからビルドする。次の 2 通りを**片方ずつ**試す。

1. `open "target/Menubar Manager.app"` で新規起動する。即終了せず、MB またはショートカットで切り替えられることを確認する。MB が見えなければ同じ .app を再度開き、設定が出ることを確認してから終了する。初回案内がすでに表示済みなら、新規起動時に設定が自動で開かなくてもよい。
2. Terminal から `./target/aarch64-apple-darwin/debug/menubar-manager` を直接実行する。設定が開き、常駐と切替ができることを確認して終了する。

[LSUIElement](https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/accessory) を指定した .app では、すでに Accessory で [setActivationPolicy](https://developer.apple.com/documentation/appkit/nsapplication/setactivationpolicy(_:)) が false を返すケースがあった。変更要求が失敗し、実際の状態も Accessory でない場合だけ「常駐モードに切り替えられません」で停止する。

## 3. B 版の実機試験表

2026-12-14、M1 Max、macOS 26.6.2、SDK 26.5、rustc 1.100.1。**元の `e2a58a3` は .app 起動直後に終了した（exit 1）。以下は Mac 側で起動判定のみ手元修正した結果**。修正コミットから再生成した .app の確認はこれから。初回はプライバシー権限を付けずに開始し、再試験では OS ビルド番号・画面倍率・接続構成も記録する。

| 番号 | 操作 | 期待結果 | 結果 |
| --- | --- | --- | --- |
| 01 | 初回起動。項目が多く MB が見えない条件でも試す | 設定と並べ方が開き、キーの登録状態を読める。Dock に常駐しない。許可要求が出ない | ○ 手元修正後に案内を確認。内蔵画面では MB と区切りがノッチに隠れた |
| 02 | ⌘ ドラッグで左から「隠す項目、区切り、残す項目、MB」に並べる。左クリックで 10 往復。隠したまま 15 秒待つ | 5,000 pt の要求で左だけが退避し、右は操作可能。自動では戻らず再クリックで元の並び。実際の幅も記録 | ○ 5,002 pt ⇔ 26 pt で 10 往復。自動復帰なし |
| 03 | MB を右クリック。Control + クリックも試す | 左クリックの動作と競合せず「再表示」「設定…」「終了」が使える。再表示を繰り返しても通常幅 | ○ 右クリックメニューを確認 |
| 04 | 別アプリ前面で ⌃⌥⌘M を押す。長押し・キー解放も試す | 1 回だけ切り替わり、次の押下で戻る。入力監視の要求なし | ○ 長押しでも 1 回。入力監視の要求なし |
| 05 | 修飾キーと英字を変更して適用。終了して同じ .app を再起動 | 新キーだけが機能し、設定も保持。再起動時は必ず通常幅 | ○ 再起動後も保持。旧キーは無効 |
| 06 | 他アプリが登録済みの組み合わせを適用。次に本アプリ終了中に保存済みキーを他アプリで占有し再起動 | 重複の検出可否と受信側を確認。登録エラーなら理由を表示して旧キーを維持。修正版は注意書きも確認 | ✕ 他アプリとの重複を検出できず。後から登録した側が受信 |
| 07 | 隠した状態で同じ .app を Finder から再度開く。MB を区切りの左にした場合も試す | 既存プロセスが通常幅に戻し、設定を開く。項目が二重に増えない。MB が見えなくても設定から終了できる | ○ MB が画面外でも復旧。二重起動なし |
| 08 | 並びを控え、隠した状態で終了して再起動。Mac の再起動後にも確認 | 終了で自作 2 項目だけが消える。次回は通常幅。自動保存名で MB と区切りが元の位置に戻るかを別に記録 | ○ アプリ終了・再起動後の並びを確認。Mac 自体の再起動は要確認 |
| 09 | 設定でログイン時起動をオン。必要なら「一般 → ログイン項目と機能拡張」で許可。システム設定側で一度拒否・復帰も試す | オフ、承認待ち、オン、登録エラーを区別。アプリに戻ると再取得。署名エラー時は理由を記録 | △ アドホック署名の .app は /Applications に置いても「利用できません」 |
| 10 | オンでログアウト・再ログイン。オフにしてもう一度試す | オン時だけ 1 回、案内なしで通常幅で起動する。オフ時は起動しない。OS のウインドウ再開設定も確認 | 一部未試験。登録後の実ログインを要確認 |
| 11 | 隠した状態で外部画面を接続・取り外し。主画面、表示倍率を変更 | 画面構成変更の通知で通常幅に戻る。両画面の並び、ノッチ、MB 操作可否を記録 | 一部未試験。外部画面での復帰を要確認 |
| 12 | スリープ復帰、Spaces、全画面、自動非表示、長いメニューのアプリで切替 | 操作不能や空白の残留がない。通常幅でも収まらない項目を区別。構成変更通知の有無も記録 | 一部未試験。各条件での切替を要確認 |
| 13 | 一連の操作中にプライバシーの許可要求を確認 | アクセシビリティ・入力監視・画面収録の要求なし。要求が出たら許可せず、操作と要求元を記録 | ○ いずれの許可要求もなし |

**復旧順**　ショートカットで戻す、同じ .app を開き直す、設定の「通常幅に戻す」または「アプリを終了」を使う。それでも操作できなければアクティビティモニタで `menubar-manager` のみ終了する。通常幅でも見えないときは外部画面で MB と区切りを右へ移す。自動配置は行わない。

### ショートカットの重複

[Carbon の公開 SDK ヘッダー（11.3 のミラー）](https://github.com/phracker/MacOSX-SDKs/blob/master/MacOSX11.3.sdk/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/Versions/A/Headers/CarbonEvents.h#L15428-L15476)では、同じキーを複数のアプリが登録でき、排他的な登録同士など一部の衝突は `eventHotKeyExistsErr` になる。[global-hotkey 0.11.0](https://docs.rs/crate/global-hotkey/0.11.0/source/src/platform_impl/macos/mod.rs) は通常キーで `kEventHotKeyExclusive` を指定する。それでも今回の相手アプリとの組み合わせではエラーが返らなかった。後から登録した側が受信したのは今回の実測であり、全アプリに共通する優先順位とは限らない。

[CopySymbolicHotKeys](https://github.com/phracker/MacOSX-SDKs/blob/master/MacOSX11.3.sdk/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/Versions/A/Headers/CarbonEvents.h#L15555-L15571) の対象はシステム設定のショートカット。第三者アプリの登録を網羅して重複を事前判定する公開 API は確認できなかった。入力監視は使わず、設定画面で知らせる。重複時は別のキーを選んで両方のアプリで試す。

### ログイン時起動の条件

- .app を同じ場所に置き、[SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) の状態を読む。未登録なら利用者が登録を選べる。承認待ちの場合はシステム設定で許可する。単体バイナリからは登録しない。
- 今回は `/Applications` でも登録ボタンが無効だった。[実装](../crates/menubar-manager/src/macos/login.rs)では、未登録・有効・承認待ち以外（[notFound](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum/notfound) など）で操作を無効にする。これは登録前の判定であり、[署名エラー](https://developer.apple.com/documentation/servicemanagement/ksmerrorinvalidsignature)が返されたことを意味しない。実際のステータス値と原因は未確定。
- [Apple TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) によると、アドホック署名ではビルドをまたいでアプリの同一性を安定して追跡できない。正式な署名（Developer ID）が必要な可能性がある。今回、署名鍵を用いた比較は行っていない。利用できる署名済み配布版ができた段階で、同じ場所と Bundle ID で状態・登録結果・再ログインを確認する。

## 4. CI と費用

[GitHub Actions](../.github/workflows/ci.yml) は main 宛ての PR と main への反映時に動く。リポジトリは読み取りのみ、チェックアウト時の認証情報を永続化しない。配布用証明書・公証情報・ユーザー設定のシークレットを使わない。同じ ref の古い実行を取り消し、各ジョブを 10 分で打ち切る。

| ジョブ | 標準ランナー | 内容 |
| --- | --- | --- |
| linux | `ubuntu-latest` | 整形、check、テスト、Clippy |
| macos | `macos-26`（ARM64） | CPU と SDK 確認、check、テスト、Clippy、Apple Silicon ビルド、.app の作成とローカル署名検証 |

2026-12-14 に GitHub 公式の[ランナー一覧](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)と[料金表](https://docs.github.com/en/billing/reference/actions-runner-pricing)を確認。非公開リポジトリのプラン付属枠超過時の標準単価は macOS が 0.062 米ドル/分、Linux x64 が 0.006 米ドル/分。実際の請求はプランと残枠による。CI では GUI の操作やログイン項目登録を行わない。
