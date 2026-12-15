# obake の調査記録　macOS のメニューバー管理でどこまでできるか

2026-12-14 調査。対象は macOS 26 Tahoe。製品の公式説明、版を固定した公開実装、Apple の仕様を区別した。初期調査後に実施した [旧 Rust 版の実機試験](legacy-rust.md)と [B 案の設計](design.md)も参照。

**最初の検証点は、区切りを広げたときの OS の挙動。** AppKit は自分の領域の幅を指定できる。他社の項目をまとめて隠し、元に戻すことまでは保証しない。この差があるため、利用者が手で並べた状態で、対応する OS と画面ごとに試験する。

## 機能比較

[Thaw 公式 FAQ](https://www.getthaw.app/faq)によると Ice から派生したのは Thaw 2 系で、27 向けの Thaw 3 は別実装。[Bartender サポート](https://www.macbartender.com/Bartender6/support/)は Tahoe で 6 を案内している。以下はこの組み合わせに限定した。

| 機能 | Bartender 6 | Thaw 2.1.0 | Ice 0.11.12 |
| --- | --- | --- | --- |
| 隠す・再表示 | 通常／非表示／常時非表示。クリック・ホバー・スクロール等 | 同様の区分、自動で再び隠す、Zen Mode で一括抑止 | 同様の区分、空白クリック・ホバー・スワイプ、自動で再び隠す |
| 並べ替え | レイアウト編集、グループ、プリセット | ドラッグ、グループ、スペーサー、プロファイル | ドラッグで個別に配置。グループ等は計画段階 |
| ノッチ・幅不足 | 表示中の項目を一時的に退避。下段に Bartender Bar | 下段の Thaw Bar。ノッチ右の空き幅を計算 | 下段の Ice Bar。重なるアプリメニューの一時退避 |
| ホットキー・検索 | カスタムキーと Quick Search で検索・表示・実行 | セクション切替、検索・実行、自動再非表示の切替 | セクション切替、検索パネル、別バーの切替 |
| 項目ごとの条件 | 電池・Wi-Fi・場所・日時等で指定項目を表示、プリセット適用 | 電源・アプリ・VPN・時刻・アイコンの変化等を組み合わせて移動 | トリガーはロードマップで未完。自動再非表示は実装済み |
| 見た目 | 色・グラデーション・影・枠・角丸・間隔、Space 別 | 色・影・枠・形状・間隔、壁紙連動、Space 別 | 色・影・枠・形状、間隔はベータ |
| 権限 | サポートはアクセシビリティと画面収録の設定を案内。下段・検索時にキャプチャ表示が出得る | アクセシビリティ必須。画面収録を拒否しても検索・下段にはアプリアイコンを使える | アクセシビリティ必須、画面収録は任意 |

比較の根拠

- Bartender の[製品仕様](https://www.macbartender.com/Bartender6/)、[変更履歴](https://www.macbartender.com/Bartender6/release_notes/)、[キャプチャ表示の説明](https://www.macbartender.com/Bartender5/ScreenCaptureMenuBarItem/)（6 の製品ページからのリンク）。[7 の説明](https://www.macbartender.com/bartender7/)にある画面収録なしの代替表示やマウス移動不要という仕様を 6 に当てはめていない。
- Thaw の[機能一覧](https://github.com/thaw-app/Thaw/blob/2.1.0/README.md)、[2.1.0 リリース](https://github.com/thaw-app/Thaw/releases/tag/2.1.0)、[権限の説明](https://www.getthaw.app/docs/thaw/permissions)。README は複数世代を扱うため、版の要件はリリース記載を優先した。
- Ice の[機能一覧と未完項目](https://github.com/jordanbaird/Ice/blob/0.11.12/README.md)、[権限定義](https://github.com/jordanbaird/Ice/blob/0.11.12/Ice/Permissions/Permission.swift#L116-L158)。

## 仕組みと制約

### 自分の区切りの幅を使う

[NSStatusBar](https://developer.apple.com/documentation/appkit/nsstatusbar) から操作用と区切り用の [NSStatusItem](https://developer.apple.com/documentation/appkit/nsstatusitem) を作る。両方を強参照し、別々の [autosaveName](https://developer.apple.com/documentation/appkit/nsstatusitem/autosavename-swift.property) を指定する。利用者が ⌘ を押して移動できる項目を区切りの左に置く。区切りの [length](https://developer.apple.com/documentation/appkit/nsstatusitem/length) を大きくして左の項目が表示領域から押し出されることを期待し、通常幅に戻して再表示を試みる。[Ice の幅の選択](https://github.com/jordanbaird/Ice/blob/0.11.12/Ice/ControlItem/ControlItem.swift#L148-L168)と [Thaw の幅の選択](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/MenuBar/ControlItem/ControlItem.swift#L31-L76)にこの手法がある。

幅はポイント単位。何を優先して残すか、巨大な幅を認めるかは OS 次第。自分の [isVisible](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible) も、幅不足で一時的に見えないときに true を返し得る。これで非表示成功を判定できない。操作ボタンが消える場合に備え復帰経路を別に持つ。固定のシステム項目、右から左への言語環境、画面ごとに異なる並びは未保証。

### 他の項目を探す・押す・並べ替える

| 操作 | 使える仕組みと公開実装 | 残る制約 |
| --- | --- | --- |
| 発見・同定 | [CGWindowListCopyWindowInfo](https://developer.apple.com/documentation/coregraphics/cgwindowlistcopywindowinfo(_:_:)) で Window Server のウインドウ ID・所有者・矩形を取得。[AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement_h) でアプリが公開する属性や子要素を読む | ウインドウの一覧とステータス項目の一覧は一致しない。画面収録を許可していないと名前等は省かれる。再起動で変わる ID や代理ホストの PID 単独で保存しない |
| 実行 | 対象が対応すれば [AXUIElementPerformAction](https://developer.apple.com/documentation/applicationservices/1462091-axuielementperformaction) で AXPress を依頼。[Thaw の実装](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/MenuBar/MenuBarItems/AXItemActivator.swift)は反応を確認する | 対応する操作は相手次第。タイムアウトでも実行済みの可能性があるので無条件に再送しない |
| 移動 | [CGEvent.post](https://developer.apple.com/documentation/coregraphics/cgevent/post(tap:)) と [maskCommand](https://developer.apple.com/documentation/coregraphics/cgeventflags/maskcommand) で ⌘ ドラッグ相当を送信。[Ice](https://github.com/jordanbaird/Ice/blob/0.11.12/Ice/MenuBar/ItemManagement/MenuBarItemManager.swift#L1490-L1520) は移動開始に ⌘ を付け、[Thaw](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/MenuBar/MenuBarItems/MenuBarItemManager/MenuBarItemEventTypes.swift#L23-L55) はドラッグ途中にも対応する | 移動専用の公開 API ではない。ユーザーの操作と競合し、OS が戻す項目もある。実装するなら手動操作中は中止、対象を再同定し移動後に再検査。失敗を繰り返さない |
| より詳しい列挙・画像 | [Ice の非公開シンボル](https://github.com/jordanbaird/Ice/blob/0.11.12/Ice/Bridging/Shims/Private.swift#L96-L111)と [Thaw のシンボル](https://github.com/thaw-app/Thaw/blob/2.1.0/Shared/Bridging/Shims.swift#L114-L203)に CGSGetProcessMenuBarWindowList がある。Thaw は [ScreenCaptureKit と非公開 SkyLight の経路](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/Utilities/ScreenCapture.swift#L78-L128)を併用 | 画面外の項目を公開 API で常に撮れるとは限らない。非公開シンボルには互換性保証がなくストア審査にも抵触するため採用しない |

Bartender は内部実装を公開していない。公式サポートで確認できるのは、6 の Tahoe 版が配置維持のため定期的にポインタを動かし、オンデマンドに変更できることまで。特定の API の利用は断定しない。

### ノッチ・検索・ショートカット

- [NSScreen.safeAreaInsets](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets) と [auxiliaryTopRightArea](https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytoprightarea-gr2n) はカメラを避ける領域の手掛かり。[Thaw の幅計算](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/MenuBar/MenuBarItems/MenuBarItemManager/MenuBarItemManager+NotchOverflow.swift#L14-L60)のように実際の項目幅も必要。下段の独自パネルは別 UI であり、アイコン画像を描いても元のメニューは動かない。名前検索・選択対象の再確認・実行まで別途設計する。
- 通常キーの組み合わせは [Thaw のホットキー登録](https://github.com/thaw-app/Thaw/blob/2.1.0/Thaw/Hotkeys/HotkeyRegistry.swift#L168-L195)と同種の RegisterEventHotKey を候補にする。[global-hotkey 0.11.0 の macOS 実装](https://docs.rs/crate/global-hotkey/0.11.0/source/src/platform_impl/macos/mod.rs)ではメディアキーが別のイベントタップ経路。初版は通常キーのみとし、競合時に別の組み合わせを選べるようにする。全キーの監視は避ける。

### Swift 版のショートカット重複（2026-12-15）

[HotKeys.swift](../macos/obake/HotKeys.swift) は `RegisterEventHotKey` に `kEventHotKeyExclusive` を指定する。[CarbonEvents.h の仕様](https://github.com/phracker/MacOSX-SDKs/blob/master/MacOSX11.3.sdk/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/Versions/A/Headers/CarbonEvents.h#L15404-L15490)では、別プロセスが同じ組み合わせを排他登録済みなら `eventHotKeyExistsErr`（−9878）が返る。このエラーだけを「使用中」と扱う。ほかのエラーはコードを表示する。実機では登録が成功しても後から登録したアプリだけが反応する例があった。常に後勝ちとは限らず、登録の成功だけで配信先は分からない。

[CopySymbolicHotKeys](https://github.com/phracker/MacOSX-SDKs/blob/master/MacOSX11.3.sdk/System/Library/Frameworks/Carbon.framework/Versions/A/Frameworks/HIToolbox.framework/Versions/A/Headers/CarbonEvents.h#L15555-L15601) から得た有効なシステムショートカットの仮想キーコードと修飾キーを照合する。機能名、アプリ固有のメニュー設定、他社アプリの登録一覧や後からの横取りは取得できない。従って警告は参考情報とし、登録や既存設定を自動で変更しない。起動時の合成入力はほかのアプリの操作を実行し得るうえ、その後の競合も判定できない。代わりに、登録済みキーの押下を実際に受信した時刻だけを設定に表示する。入力監視や時刻の保存は行わない。

**既定は ⌃⌥⌘M を維持する。** [Ice 0.11.12](https://github.com/jordanbaird/Ice/blob/0.11.12/Ice/Settings/SettingsManagers/HotkeySettingsManager.swift#L9-L44) は初期状態では割り当てなし（[GPLv3](https://github.com/jordanbaird/Ice/blob/0.11.12/LICENSE)、設定の確認のみ）。[Raycast の公式ガイド](https://manual.raycast.com/keyboard-shortcuts)では Mac の起動キーは ⌘Space で変更可能。[Bartender 6](https://www.macbartender.com/Bartender6/) はカスタムキー対応を明記しているが、同じ既定値を使うとの記載は確認できなかった。固定の重複を避けられる根拠がなく、既存の操作を変える利点は小さい。個別の割り当てには設定の別候補と[両方のアプリでの試験](macos.md)で対応する。

## OS ごとの判断

| macOS | 根拠と扱い |
| --- | --- |
| 13 Ventura | [SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) が利用可能。ログイン時起動だけならここまで遡れるが、初期の試験対象外 |
| 14 Sonoma | Ice の最低版。[SCScreenshotManager](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager) が利用可能。サポートを広げる場合の下限候補 |
| 15 Sequoia | [Apple のリリースノート](https://developer.apple.com/documentation/macos-release-notes/macos-15-release-notes)は旧 CGWindowListCreateImage 等の警告と ScreenCaptureKit への移行を案内。[Thaw 2.2.0 RC](https://github.com/thaw-app/Thaw/releases/tag/2.2.0-rc)でも 15 固有の画像欠落を修正。26 の次に別途試す |
| **26 Tahoe** | **Apple Silicon の 26.x に絞って検証開始**。[Thaw の既知事項](https://www.getthaw.app/docs/thaw/frequent-issues)には Control Center に代理表示される項目の同定、モニター変更、自動非表示の問題がある。[Ice の開発版](https://github.com/jordanbaird/Ice/releases/tag/0.11.13-dev.2)にも透明メニューバーの描画差が残る。ポイント更新ごとに再試験 |
| 27 | [Thaw 公式の世代差](https://www.getthaw.app/docs/thaw/permissions)ではレイアウト保存方法が変わり別のファイルアクセスが加わる。26 での合格を引き継がず、別の検証対象にする |

これは動作保証の範囲を決めるための提案。Cargo のターゲット指定だけで最低 OS 版は決まらない。

## 権限と配布

| 機能 | 必要性と拒否時の扱い |
| --- | --- |
| 自分の項目・メニュー、利用者自身の ⌘ ドラッグ | obake はアクセシビリティ、入力監視、画面収録を要求しない。表示設定の許可は別途確認 |
| 他アプリの AX 操作・合成入力 | [AXIsProcessTrustedWithOptions](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions) と [CGPreflightPostEventAccess](https://developer.apple.com/documentation/coregraphics/cgpreflightposteventaccess()) を用途別に確認。拒否時は自動操作を止める。キーの傍受に関わる入力監視は別枠 |
| 他アプリの実画像・壁紙取得 | 画面収録の許可が必要になる。将来は [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos) で対象を限定し、拒否時は名前や通常のアプリアイコンに戻す。画像を保存しない。OS の収録インジケータを妨げない |
| ログイン時起動 | 利用者の明示選択後に [register()](https://developer.apple.com/documentation/servicemanagement/smappservice/register())。承認待ちはオンとみなさない |

[Apple の WWDC 解説](https://developer.apple.com/videos/play/wwdc2019/701/)はウインドウ名の制限、入力監視、合成イベントの許可の違いを説明している。画面収録の許可は、他の項目の移動権限を兼ねない。

- **軽量版**では App Sandbox を外す前提を置かず、署名したサンドボックス版でも幅と通常キー登録を試す。Cargo からの単体起動では Sandbox を検証できない。[審査ガイドライン 2.4.5、2.5.1](https://developer.apple.com/app-store/review/guidelines/)は Mac App Store に適切な Sandbox、公開 API と本来の用途での利用を求める。極端な幅の利用が認められる保証はない。
- **他社アプリの操作を行う版**では、[Apple が Sandbox 非互換とする支援アプリの AX 利用](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)に該当する可能性が高い。Sandbox 外の直接配布を想定する。非公開 API 依存版はストアの候補から外す。Sandbox 外でもプライバシー許可が必要。
- **直接配布**は安定した Bundle ID の .app を用意し、[Developer ID Application で署名](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac)、Hardened Runtime と安全なタイムスタンプを有効化。ZIP または DMG を [notarytool で公証](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)し、受理後に [stapler でチケットを .app または DMG に添付・検証](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。配布物を別の Mac で開き Gatekeeper の判定も確認する。公証とストア審査、App Sandbox は別の仕組み。

## ライセンスと調査の範囲

[Ice 0.11.12 の LICENSE](https://github.com/jordanbaird/Ice/blob/0.11.12/LICENSE#L634-L640) と [Thaw 2.1.0 の LICENSE](https://github.com/thaw-app/Thaw/blob/2.1.0/LICENSE#L634-L641) は GNU GPL v3。各末尾のプログラム名入りの告知は v3 またはそれ以降を選択可能としている。派生物を配布する場合は GPL のライセンス表示や対応するソースの提供等を検討する必要がある。Bartender は商用製品で公式の説明のみ参照した。

このリポジトリには各製品のコード・画像・アイコンを取り込まず、製品名は比較のためだけに使った。obake の自作部分には [MIT ライセンス](../LICENSE) を適用する。Rust 依存の出典は[設計](design.md)を参照。
