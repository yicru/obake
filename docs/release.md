# obake のリリース

[Release ワークフロー](../.github/workflows/release.yml)と手元の Mac は同じ [release.sh](../scripts/release.sh) を実行する。Apple Silicon の macOS 26 と Xcode 26 系を使う。通常の[ソースビルド](../README.md#build-from-source)は Command Line Tools だけでもよい。

## 配布形式

- 初回インストールと Sparkle 2 の更新には同じ arm64 ZIP を使う。ZIP の中のアプリに公証チケットを添付でき、DMG の作成やマウントの工程が増えない。
- GitHub Release に ZIP と署名済みの `appcast.xml` を一緒に添付する。[最新版の固定 URL](https://github.com/yicru/obake/releases/latest/download/appcast.xml) から、その版専用の ZIP を参照する。別の Pages サイトやデプロイ権限は不要。フィードには最新の安定版 1 件を載せる。
- **外部配布には、リポジトリと Release を匿名で読めることが必要。** 非公開のままだと、ログインしていない利用者と Sparkle は取得できない。クライアントには GitHub トークンを入れない。公開範囲の変更はオーナーが判断する。
- Bundle ID は [obake.xcconfig](../macos/obake.xcconfig) の `OBAKE_BUNDLE_ID` に定義する。公開後は同じ Bundle ID、Developer ID のチーム、Sparkle 鍵を維持する。

## 初回準備

1. 有効な Apple Developer Program のチームと契約を確認する。Mac のキーチェーンアクセスで「証明書アシスタント → 認証局に証明書を要求」から CSR をディスクに保存する。Account Holder が [Certificates, Identifiers & Profiles](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) で **Developer ID Application** を選び、CSR を登録する。ダウンロードした `.cer` を同じ Mac に追加し、「自分の証明書」で秘密鍵が付いていることを確認する。証明書と秘密鍵の組をパスワード付き `.p12` として書き出す。
2. [App Store Connect](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/) の「ユーザとアクセス → 統合 → App Store Connect API」を開く。必要なら Account Holder が API 利用を申請する。Account Holder または Admin が「チームキー」で公証用の鍵を作成し、Developer ロールで公証を確認する。Key ID と Issuer ID を控え、1 度だけ取得できる `.p8` を安全に保管する。この手順はチームキーを使用する。
3. リポジトリの Settings → Secrets and variables → Actions に下表の値を登録する。鍵の中身はログ、コマンド引数、リポジトリに残さない。タグを作成できる人を信頼できるメンテナーに制限し、リリースするコミットを確認する。

| Actions Secret / ローカル環境変数 | 内容 |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | 証明書と秘密鍵 1 組を含む .p12 全体の Base64（1 行） |
| `DEVELOPER_ID_P12_PASSWORD` | .p12 の書き出し時に付けたパスワード（1 行） |
| `ASC_KEY_ID` | チームキーの Key ID |
| `ASC_ISSUER_ID` | チームの Issuer ID |
| `ASC_PRIVATE_KEY` | .p8 の PEM 本文を先頭・末尾行と改行ごと登録 |
| `SPARKLE_PRIVATE_KEY` | [Sparkle 2.11](https://sparkle-project.org/documentation/) の Ed25519 秘密鍵。32 バイトのシードを Base64 化した 1 行。対応する公開鍵は [Info.plist](../macos/obake/Info.plist) の `SUPublicEDKey` |

## 試験と公開

```sh
./scripts/release.sh --dry-run v0.3.0 3
```

PR と、Actions → Release → Run workflow で `verify_tag` を空欄にした場合も同じドライランになる。Apple への送信や GitHub への公開は行わない。アドホック署名と使い捨ての Ed25519 鍵で `build/dry-run/` に ZIP と appcast を作り、再展開したアプリの署名、ZIP と XML の署名、XML の構文を検証する。使い捨ての公開鍵は作業コピーにだけ入る。ドライランの成果物は配布しない。

### タグを作らずに実署名と公証を試す

Actions → Release → Run workflow で、内容を確認したリポジトリ内のブランチを選び、`verify_tag` に `v0.3.0` のような検証用バージョンを入力する。CLI からは次のように起動できる。

```sh
gh workflow run release.yml --ref main -f verify_tag=v0.3.0
```

`verify-signed` は上表の Secrets でタグ公開と同じ署名・公証・検証を行い、キーチェーンの検索リストが元に戻ったことも確認する。対象は指定したブランチのコードで、`verify_tag` はバージョンを決めるだけ。リポジトリは読み取り権限のみで、タグや Release は作らず、最新版の appcast も変更しない。ZIP と appcast は Actions の `obake-signed-verification` artifact に 1 日だけ保存する。公開リポジトリの artifact は GitHub にサインインした閲覧者が取得できる。検証用の appcast は配布に使わない。

### ローカルでの実署名とタグ公開

上表の 6 変数を秘密管理ツールから注入済みの Mac では、次のコマンドで本番と同じ署名と公証を行う。引数は公開予定のタグと直前より大きいビルド番号。出力は `build/release/` で、ローカル実行は公開しない。

```sh
./scripts/release.sh v0.3.0 3
```

- 秘密情報が不足していれば名前を表示して停止する。秘密鍵とアプリの公開鍵が一致しない場合も停止する。
- 一時キーチェーンに証明書を取り込み、署名の間だけユーザーの検索リストに追加する。[Sparkle の XPC、補助ツール、フレームワーク](https://sparkle-project.org/documentation/sandboxing/#code-signing)、アプリの順で Developer ID 署名する。全て Hardened Runtime とタイムスタンプを有効にする。App Sandbox は使用せず、追加の entitlements やライブラリ検証の例外は不要。終了時に一時ファイルとキーチェーンを削除する。
- [notarytool](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) の `Accepted` を確認後、.app に staple し、配布用 ZIP を作り直す。再展開後に `codesign`、`stapler validate`、`spctl` を通し、Sparkle の `sign_update` で最終 ZIP と appcast に署名する。
- 公開時はレビュー済みのコミットに前回より新しい `vMAJOR.MINOR.PATCH` タグを付けて push する。安定版だけを順番に公開する。Actions はタグの数字を表示バージョンに、Release ワークフローの実行番号 + 2 を `CFBundleVersion` と `sparkle:version` に使う。従来のビルド番号 2 を超えるようにしている。古いタグの再実行で最新版を巻き戻さない。両方の検証が済むと `gh release create` がファイルを添付し、最新版として公開する。

## 移行と実機確認

- **旧版**　旧版で「ログイン時に起動」をオフにして終了する。[SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) は実行中のメインアプリの登録を扱う。新版から旧 Bundle ID を指定して解除する API はない。「システム設定 → 一般 → ログイン項目と機能拡張」に旧版が残った場合は旧版の項目だけ取り除く。新版を「アプリケーション」に置いてから必要に応じて再登録し、再ログインで一度だけ起動することを確認する。
- **初回移行**　テスト用ユーザーで旧版のキーを変更し、案内を閉じておく。新版でキー・既読・印と区切りの位置を確認する。位置は AppKit の保存値がある場合に引き継ぐ。新版で再変更した設定が次回起動で戻らないこと、別の新規ユーザーでは案内が出ることも試す。
- **配布物**　別の Mac でブラウザから ZIP をダウンロードし、展開して「アプリケーション」に移す。オフラインでも Gatekeeper を通って起動できること、署名者とチケット、英語と日本語のメニューを確認する。
- **更新**　ログアウト状態のブラウザで固定 URL と ZIP に到達できることを確認する。初回公開後は「アップデートを確認…」で最新版と表示されること、自動確認のオン・オフが再起動後も保たれることを試す。次版で旧版からのダウンロード、検証、置換、再起動と設定の保持を確認する。
