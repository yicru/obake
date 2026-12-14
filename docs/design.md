# MVP と Rust の構成案

**B を推す。** 「よく使う項目を残して、残りをすぐ呼び戻す」ことを最初の利用目的にする。自分の項目だけを管理すれば、初回にアクセシビリティや画面収録の許可を求めずに済む見込みがある。まず [MacBook Pro での試験](macos.md)で幅による切替が安定することを確認する。ノッチの裏にある項目まで確実に呼び出したい場合は C の調査を優先する。

| 案 | 何ができるか | 費用・限界 |
| --- | --- | --- |
| A　手動整理 | ⌘ ドラッグで手動配置。操作メニューで区切り左側の表示・非表示を切り替え、終了で解放 | 最小。操作ボタンを見失うと復帰しづらい。展開しても幅不足は残る |
| **B　日常利用** | A にワンクリック、変更できるグローバルホットキー、任意のログイン時起動、設定と復旧操作を追加 | 通常キーの競合、ログイン項目の承認、復帰経路を実機試験。項目ごとの自動配置は行わない |
| C　ノッチ優先 | 下段パネルで名前検索し、選んだ項目を一時表示または実行。画像取得はオプトイン | AX による同定と操作が必要になり得る。公開 API で同定できない項目、合成入力の競合、Sandbox 制限があり、対応項目を絞る必要がある |

## 今回の到達点と判断基準

今回のコードは **A の前提を試す短い実験**。初期状態は通常幅。`MB` のメニュー操作で `|` を 8,192 pt まで広げるよう要求し、再操作または約 10 秒で通常幅を要求する。幅は動作確認用の仮値。恒久的な切替、ホットキー、ログイン時起動、設定保存はまだない。

- **続行条件**　内蔵画面で左の対象だけが退避し、右の操作ボタンが残る。10 回連続の往復で、対象が元の順序・操作可能な状態に戻る。誤配置で操作ボタンを隠した場合もタイマーで戻る。追加のプライバシー許可を求められない。
- **保留条件**　OS が幅を無視する、他の項目が戻らない、操作ボタンを確保できない場合は常時非表示を出荷しない。再現条件を記録し、幅や操作方法で解決できるかを評価する。ノッチによる幅不足だけが残る場合は C の検索と実行を分けて試す。
- **B での復旧**　起動時は通常幅。左クリックで切替、右クリックで設定・再表示・終了。ショートカット登録に失敗したら理由を表示し、既存の復帰操作を残す。再起動や画面構成変更で通常幅へ戻す。アプリを再度開く操作でも復旧できるようにする。

項目別ルール、外観変更、間隔の一括変更、常時の画面取得や配置補正は B の範囲外。自動移動や非公開 API を暗黙の代替経路にしない。[仕組み・配布上の理由](research.md)を参照。

## 依存の向き

現在は 2 クレート。OS 固有のコードを呼び出し元に閉じ込め、画面や時計に依存せず操作の順序を試験できるようにした。

| 場所 | 現在の責務 | B に進む場合 |
| --- | --- | --- |
| [menubar-core](../crates/menubar-core/src/lib.rs) | `Divider` の状態遷移。引数で単調時刻を渡す。古いタイマーを無視。標準ライブラリのみ、unsafe 禁止 | 操作とホットキーを同じ切替入力に集約。設定値の検証、復旧条件、登録競合をテスト。実験用の期限と通常の継続表示を分ける |
| [menubar-manager](../crates/menubar-manager/src/main.rs) | 実行ファイル。macOS のときだけ UI を読み込む。他 OS では案内を表示して終了 | UI 表示、設定の読み書き、OS のイベントを core の入力に変換 |
| [macos モジュール](../crates/menubar-manager/src/macos.rs) | AppKit のメインループ、2 個のステータス項目、メニュー、単発タイマー。Objective-C の呼び出し箇所を限定 | 通常キー登録と Service Management を加える時点で `menubar-macos` に切り出す。UI とは値・結果・イベントだけを受け渡す |
| 設定（未実装） | 保存なし。区切りと操作ボタンには別々の自動保存名を設定 | `menubar-core` に設定の型と既定値、アプリ側に [UserDefaults](https://developer.apple.com/documentation/foundation/userdefaults) アダプター。保存はショートカット等の選好に限り、起動時の非表示状態や他アプリの画像を記録しない |

依存は実行ファイルから core と macOS 連携へ向ける。AppKit のオブジェクトはメインスレッドで保持し、core に渡さない。`Divider::WideUntil` は幅を広げる意図だけを表し、他の項目が実際に見えるかは Mac の目視試験で判断する。

## ライブラリの選定

| 候補 | 用途・判断 |
| --- | --- |
| [objc2](https://docs.rs/objc2/0.6.5/objc2/) + [objc2-app-kit](https://docs.rs/objc2-app-kit/0.3.2/objc2_app_kit/struct.NSStatusItem.html) + [objc2-foundation](https://docs.rs/objc2-foundation/0.3.2/objc2_foundation/) | 今回採用。Rust から NSApplication、NSStatusItem、NSMenu、NSTimer と Objective-C のアクションを扱える。必要な機能だけを有効にし、所有権とセレクタの整合性を呼び出し箇所で確認する |
| [global-hotkey](https://docs.rs/global-hotkey/0.11.0/global_hotkey/) / [objc2-service-management](https://docs.rs/objc2-service-management/0.3.2/objc2_service_management/struct.SMAppService.html) | B で候補。前者はメインスレッドで通常のキーを登録し、競合を扱う。後者は SMAppService の実際の登録状態を UI に反映 |
| [core-graphics](https://docs.rs/crate/core-graphics/0.25.0/source/src/event.rs) / [objc2-core-graphics](https://docs.rs/objc2-core-graphics/0.3.2/objc2_core_graphics/struct.CGEvent.html) | C でウインドウ情報、座標、CGEvent を扱う候補。前者は Rust 向けラッパー、後者は objc2 系と合わせやすい。型・所有権の異なるバインディングの併用は避ける |
| [accessibility](https://docs.rs/accessibility/0.2.0/accessibility/) / [accessibility-sys](https://docs.rs/accessibility-sys/0.2.0/accessibility_sys/) | C で AX の属性・アクションを試す。必要な API がラッパーにない場合は sys の最小範囲だけ包む。取得不可やタイムアウトを通常のエラーとして扱う |
| [objc2-screen-capture-kit](https://docs.rs/objc2-screen-capture-kit/0.3.2/objc2_screen_capture_kit/) | C の任意のプレビュー機能。まず対象ウインドウが取得できるか試す。拒否・画面外・空画像に備え、名前での操作を残す |
| [Tauri 2](https://v2.tauri.app/learn/system-tray/) | 設定画面を Web UI で作る場合の候補。標準のトレイメニューに加え、幅制御や AX のネイティブ連携は個別に必要。現段階では導入しない |

**Swift / Objective-C の追加ソースは現段階では不要。** Rust で AppKit の Objective-C ランタイムを利用している。将来 SwiftUI や Swift 専用 API を使う場合、または未対応の非同期コールバックを Rust で安全に表現しにくい場合に限り、薄いネイティブ層を検討する。C ABI で開始・停止・結果を受け渡し、ライフサイクルとスレッドをその層に閉じる。

採用した直接依存は [objc2 0.6.5](https://docs.rs/crate/objc2/0.6.5) と [objc2-foundation 0.3.2](https://docs.rs/crate/objc2-foundation/0.3.2) が MIT、[objc2-app-kit 0.3.2](https://docs.rs/crate/objc2-app-kit/0.3.2) が Zlib / Apache-2.0 / MIT のいずれか。[Cargo.lock](../Cargo.lock) の外部依存 7 件は間接依存も含めてすべて MIT を選択できることを Cargo のメタデータで確認した。配布前にバージョンと著作権表示、ライセンス本文を確認して同梱する。
