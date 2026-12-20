# obake の構成と復旧条件

**最初の版は B 案を採用。** 利用者が自分で並べ、必要なときに呼び戻せる範囲を実装する。[旧 Rust 版の先行試験](legacy-rust.md)で内蔵画面の切替と復帰を確認した。

| 案 | 何ができるか | 費用・限界 |
| --- | --- | --- |
| A　手動整理 | ⌘ ドラッグで手動配置。操作メニューで区切り左側の表示・非表示を切り替え、終了で解放 | 最小。操作ボタンを見失うと復帰しづらい。展開しても幅不足は残る |
| **B　日常利用** | A にワンクリック、変更できるグローバルホットキー、任意のログイン時起動、設定と復旧操作を追加 | 通常キーの競合、ログイン項目の承認、復帰経路を実機試験。項目ごとの自動配置は行わない |
| C　ノッチ優先 | 下段パネルで名前検索し、選んだ項目を一時表示または実行。画像取得はオプトイン | AX による同定と操作が必要になり得る。公開 API で同定できない項目、合成入力の競合、Sandbox 制限があり、対応項目を絞る必要がある |

## 操作と復旧

- **区切り**　左クリックとホットキーを同じ処理に集め、通常幅と、接続画面の最大幅（上限 5,000 pt）を切り替える。8,192 pt の要求が実機で 5,002 pt に制限されたため、実測値を超えない 5,000 pt に下げた。OS や画面を問わず成立する上限とはみなさない。操作状態を維持するため実験用のタイマーを廃止した。
- **通常幅に戻す条件**　既定方式の起動時、右クリックの「通常幅に戻す」、設定を開くとき、Finder からの再オープン、画面構成の変更通知、終了時。通常幅に戻しても元々画面幅に収まらない項目は残り得る。
- **キーの変更**　6 組の修飾キーと英字 A〜Z から選ぶ。既定は ⌃⌥⌘M。通常のキーを RegisterEventHotKey で登録する。全キーの傍受・メディアキー用のイベントタップは使わない。新規登録に成功した場合だけ旧キーを解除し、新しいキーを保存する。登録エラー時は旧キーを残し、起動時に登録できなければ設定画面を開く。「ショートカット」が見えている間だけシステムのキー一覧を定期確認し、競合や登録エラーがあるときだけ警告と代替候補を表示する。現在の登録 ID の押下だけを処理する。
- **設定**　[UserDefaults](https://developer.apple.com/documentation/foundation/userdefaults) に `Expansion`（方式とオプション）、`ToggleShortcut`、`HasSeenSetup`、旧設定の移行済みフラグを保存する。更新の設定は Sparkle が保存する。無効な保存値は既定のキーに戻す。区切り状態は保存せず、配置復元は従来と同じ `ManagerControl` と `ManagerDivider` の自動保存名で AppKit に任せる。
- **ログイン時起動**　設定で明示的にオン・オフを押した場合だけ SMAppService の登録・解除を行う。設定を表示したとき、アプリがアクティブになったとき、変更後に [status](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.property) を読み直す。未登録・有効・承認待ち・利用不可を区別し、単体バイナリでは操作を無効化する。

## ノッチでお化けの印が見えない場合

| 案 | 判断 |
| --- | --- |
| NSStatusItem.isVisible やボタンの座標で自動判定 | 幅不足でも [isVisible](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible) は true になり得る。座標だけではノッチや複数画面での実際の操作可否を決められないため、復旧条件にしない |
| 通知から案内を開く | 通知の許可や集中モードに依存するため不採用 |
| **初回案内、登録済みキー、Finder からの再オープン** | **採用**。メニューバーをクリックできなくても、通常幅に戻して設定に入れる。案内と設定を同じウインドウにし、そこから終了もできる |

項目を自動で移動させる機能は持たない。通常幅でもお化けの印が見えなければ、表示領域の広い画面で利用者が ⌘ ドラッグで移す。項目別ルールや非公開 API は使わない。[仕組みと権限](research.md)を参照。

## Swift 版の構成

[Swift Package](../Package.swift) は共通の状態管理に加え、macOS ではアプリと物理キーのテストもビルドする。[CLT 版](../scripts/build-app-clt.sh) と [Xcode 版](../macos/obake.xcodeproj) は Swift ソースと画像、英語と日本語の文言を共有する。CLT 版は PNG と .icns を直接同梱し、Xcode 版は Asset Catalog を使う。AppKit のデリゲートが NSWindowController を保持し、設定を閉じた後はビューを解放する。

| 場所 | 責務 |
| --- | --- |
| [Session](../Sources/MenuBarCore/Session.swift) | 区切り幅と選択中のペイン。「並べ方と復旧」を離れるとき、閉じるとき、試行中の非アクティブ化で通常幅に戻す |
| [Shortcut](../Sources/MenuBarCore/Shortcut.swift) | 保存形式、登録の確定、現行 ID と押下・解放の照合 |
| [Application](../macos/obake/Application.swift) | AppKit のメインスレッドで 2 個の NSStatusItem、NSMenu、ウインドウ、復旧経路を管理 |
| [SettingsView](../macos/obake/SettingsView.swift) | NavigationSplitView と標準のグループ化フォームで設定を5ペインに分ける。試行と復旧は「並べ方と復旧」にまとめる。[英語・日本語](../macos/obake/Resources)の共通キーを使う |
| [ExpansionPanel](../macos/obake/ExpansionPanel.swift) | 透明な NSPanel が画面上の位置とキー入力を管理し、SwiftUI がメニューの形状と Liquid Glass を描く |
| [PanelPreview](../macos/obake/PanelPreview.swift) | 撮影用の環境変数を指定したときだけ、通常のアプリデリゲートに代わってサンプルを表示 |
| [HotKeys](../macos/obake/HotKeys.swift) | Carbon の公開 API で通常キーだけを登録。旧キー解放の失敗は再起動を案内 |
| [Preferences](../macos/obake/Preferences.swift) | UserDefaults と SMAppService。登録済みのキーと選択候補を区別 |

表示名、実行ファイル名、CFBundleName は `obake`。Bundle ID は [obake.xcconfig](../macos/obake.xcconfig) に定義する。[初回の移行処理](../Sources/MenuBarCore/LegacyPreferences.swift)で旧版の保存値を引き継ぐ。[配布とログイン項目の移行](release.md)も参照。切替状態は自動復元しない。`LSUIElement` と `LSMultipleInstancesProhibited` を有効にする。アドホック署名ではログイン項目の同一性や登録を保証できない。[実機試験](macos.md)では旧版と並行起動せず、同一環境で 1 本ずつ比較する。

## 展開レイアウト

既定はメニューバー。「権限」を明示的に開いたときだけ許可状態を確認する。ウインドウ列挙・画像取得は行わない。仮想バーと縦リストでは既存の印とキーが [NSPanel](../macos/obake/ExpansionPanel.swift) を開閉する。配置・復旧の案内では従来どおり区切りを直接操作できる。設定や復旧を開くと通常幅に戻り、次にパネルを開くと折りたたむ。

- **同定**　[StatusItems.swift](../macos/obake/StatusItems.swift) は `CGWindowListCopyWindowInfo(.optionAll, …)` で画面外も含めてステータスレベルのウインドウを列挙する。区切りと同じ高さ・行で左側にある他プロセスの項目を対象とする。画面ごとに折りたたみ前の ID と PID を保持し、退避後も座標が変わらない項目を照合する。複数画面で折りたたみ中に新規作成された ID は、区切りの実測幅の増分を戻した位置が対象画面に収まる場合だけ追加する。通常幅ですでに画面外と判定された項目は、同じ ID・PID で、実測増分を戻した位置が元の位置と一致する場合だけ補う。配置やアプリ名は永続化しない。macOS 26 では代理プロセスが表示することがあるため、アクセシビリティ許可時だけ各アプリの `AXExtrasMenuBar` の矩形と照合し、操作するアプリの PID を別に扱う。画面取得には表示側の ID と PID を使う。未許可時はパネルに許可の案内と「システム設定を開く…」「通常幅に戻す」だけを表示し、所有者の照合や画像取得は行わない。他アプリの所有者が一意に判明した場合はそのアプリを優先する。Control Center 自身の項目は、実寸の AX 矩形とウインドウが一対一で、既知の識別子または説明に一致する場合に表示名を補う。表示名から操作先を推測しない。特定できない行には番号付きの「不明な項目」を表示する。公開 API ではウインドウ自体が列挙されない項目もある。
- **起動時の折りたたみ**　仮想バーと縦リストでは、通常幅の区切りの位置と大きさが連続 2 回一致し、Quartz にも同じ位置の項目が現れてから全画面の配置を記録する。確認は起動時だけ、待ち時間は合計で最短 100 ms、最大 600 ms。確認中のクリックやキー入力は選んだ画面での初回表示を予約し、再度の操作で取り消せる。確認できなければ通常幅を保ち、次の表示時に再取得する。位置復元がさらに遅れた場合も、記録時に見えていた項目の ID・PID、元の画面と位置、実測した移動量が一致すれば一覧に戻す。
- **再取得**　候補が 0 件なら同じ画面を 80 ms 後、さらに 140 ms 後に確認する。直近 2 回の通常幅換算の区切り位置が一致し、画面上のメニューバーを確認でき、記録からの脱落がなければ配置を案内する。それ以外は一時的な取得失敗を案内する。「再試行」は同じ画面で取り直す。定期監視は行わない。
- **初期表示**　毎回の Quartz 一覧で項目と順序を決める。[PanelItemCache.swift](../macos/obake/PanelItemCache.swift) は、ウインドウ ID・表示側 PID・所有者名が一致し、アプリが終了していない場合だけ解決結果を再利用する。通常の所有者は同期で取得し、代理表示などで同定が必要な場合だけ最大 8 アプリずつ AX で照合する。75 ms 後に開始するアプリの通信待ちを 30 ms から 10 ms に短縮する。短縮時に通信が失敗した PID だけ、合計 90 ms の範囲で通信ごとに最大 30 ms 待って 1 回再試行する。AX 照合後に同じ画面で対象を選び直す。折りたたみや構成変更で座標が変われば新しい猶予で再照合し、その間に消えた項目や表示側 PID が変わった項目を除いてからパネルを作る。アプリの起動・終了通知で関係する項目を破棄する。画面構成の変更や通常幅への復旧では全体を破棄する。
- **画像**　両方の権限がある場合だけ、起動時を含む通常幅の観測後、折りたたむ前に見えている対象を最大 8 件ずつ並行撮影する。全体で 160 ms まで待ち、届いた画像から利用する。ScreenCaptureKit の初期化は遅延させ、同じ ID・表示側 PID のウインドウだけを `desktopIndependentWindow` で撮る。パネルを開くときは画面外も列挙し、[ignoreGlobalClipSingleWindow](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/ignoreglobalclipsinglewindow) を有効にして再取得を試みる。5 秒以内の再試行は省き、再取得の失敗、均一な画像、ほぼ透明な画像、少数の画素ノイズでは折りたたみ中の前回画像を保持する。メモリ上に最大 64 件、各 72×36 px 以内で、通常幅復帰、画面変更、権限取り消しの検出時に破棄する。連続撮影や定期更新はしない。
- **描画**　両方式とも取得画像を優先し、ない場合だけ 18 pt のアプリアイコンや代替記号を使う。透明背景の白黒記号はテンプレートとしてパネルの前景色で描き、色のある画像は元の色を保つ。縦リストでは 20×18 pt、横バーでは 28×18 pt に縦横比を保って収める。
- **実行**　アクセシビリティ許可時、対象 PID の `AXExtrasMenuBar` から矩形が一致する唯一の要素に `AXPress` を依頼する。座標をクリックできない画面外でも操作を依頼できる。未対応なら `AXShowMenu` を試し、タイムアウトなら二重実行を避けて再送しない。操作非対応や要素が得られない場合だけ一時的に区切りを戻し、同じ ID・PID で画面内と再確認した対象へクリックを送る。許可がない場合や特定できない場合には設定と通常幅への復旧を使う。対象アプリが操作を受け付けるかは[実機試験](macos.md)で確認する。

## 旧 Rust 版の構成と依存関係

実行ファイルと純粋ロジックの 2 クレートを維持する。UI と OS 連携の利用者が同じアプリ内に限られるため、個別のモジュールに分けた。AppKit オブジェクトはメインスレッドで保持する。

| 場所 | 責務 |
| --- | --- |
| [menubar-core](../crates/menubar-core/src/lib.rs) | 通常幅・拡張幅の切替、キーの検証・保存形式、登録変更時の状態管理。標準ライブラリのみ、unsafe 禁止 |
| [menubar-manager](../crates/menubar-manager/src/main.rs) と [macos](../crates/menubar-manager/src/macos.rs) | macOS 向けの依存とコードの分離、ステータス項目、メニューとアプリイベント |
| [settings](../crates/menubar-manager/src/macos/settings.rs) | 初回案内、選択肢、状態とエラーの表示、通常幅への復帰と終了の入口 |
| [hotkeys](../crates/menubar-manager/src/macos/hotkeys.rs) | ホットキー登録、押下イベントと選好の読み書き |
| [login](../crates/menubar-manager/src/macos/login.rs) | ログイン項目の状態確認と登録変更 |

### 旧版でのライブラリ選定

| 候補 | 用途・判断 |
| --- | --- |
| [objc2](https://docs.rs/objc2/0.6.5/objc2/) + [objc2-app-kit](https://docs.rs/objc2-app-kit/0.3.2/objc2_app_kit/struct.NSStatusItem.html) + [objc2-foundation](https://docs.rs/objc2-foundation/0.3.2/objc2_foundation/) | 今回採用。Rust から NSApplication、NSStatusItem、NSMenu、NSTimer と Objective-C のアクションを扱える。必要な機能だけを有効にし、所有権とセレクタの整合性を呼び出し箇所で確認する |
| [global-hotkey](https://docs.rs/global-hotkey/0.11.0/global_hotkey/) / [objc2-service-management](https://docs.rs/objc2-service-management/0.3.2/objc2_service_management/struct.SMAppService.html) | B で採用。前者はメインスレッドで通常のキーを登録し、登録エラーを扱う。後者は SMAppService の実際の登録状態を UI に反映 |
| [core-graphics](https://docs.rs/crate/core-graphics/0.25.0/source/src/event.rs) / [objc2-core-graphics](https://docs.rs/objc2-core-graphics/0.3.2/objc2_core_graphics/struct.CGEvent.html) | C でウインドウ情報、座標、CGEvent を扱う候補。前者は Rust 向けラッパー、後者は objc2 系と合わせやすい。型・所有権の異なるバインディングの併用は避ける |
| [accessibility](https://docs.rs/accessibility/0.2.0/accessibility/) / [accessibility-sys](https://docs.rs/accessibility-sys/0.2.0/accessibility_sys/) | C で AX の属性・アクションを試す。必要な API がラッパーにない場合は sys の最小範囲だけ包む。取得不可やタイムアウトを通常のエラーとして扱う |
| [objc2-screen-capture-kit](https://docs.rs/objc2-screen-capture-kit/0.3.2/objc2_screen_capture_kit/) | C の任意のプレビュー機能。まず対象ウインドウが取得できるか試す。拒否・画面外・空画像に備え、名前での操作を残す |
| [Tauri 2](https://v2.tauri.app/learn/system-tray/) | 設定画面を Web UI で作る場合の候補。標準のトレイメニューに加え、幅制御や AX のネイティブ連携は個別に必要。現段階では導入しない |

採用した直接依存は objc2 と objc2-foundation が MIT、objc2-app-kit と objc2-service-management が Zlib / Apache-2.0 / MIT のいずれか、global-hotkey が Apache-2.0 / MIT のいずれか。Apple Silicon 向けの間接依存 unicode-ident は MIT または Apache-2.0 に加えて Unicode-3.0 の条件がある。配布前に [Cargo.lock](../Cargo.lock) に従い間接依存も含めた著作権表示とライセンス本文を同梱する。
