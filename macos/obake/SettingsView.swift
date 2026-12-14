import AppKit
import MenuBarCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var app: AppController
    @ObservedObject var preferences: Preferences

    private var folded: Bool { app.session.divider == .wide }

    var body: some View {
        VStack(spacing: 0) {
            switch app.session.page {
            case .arrange, .trial:
                guide
            case .recovery:
                recovery
            case .settings, nil:
                settings
            }
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 400, idealHeight: 450)
        .onExitCommand(perform: app.close)
    }

    private var status: some View {
        HStack {
            Image(folded ? "menubar-folded" : "menubar-normal")
                .renderingMode(.template).accessibilityHidden(true)
            if folded {
                Text("折りたたみ中")
            } else {
                Text("区切りは通常幅です")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            HStack {
                status
                Spacer()
                Button("並べ方を見る", action: app.openGuide)
                Button("見えないとき", action: app.openRecovery)
            }
            .padding()
            Form {
                Section {
                    HStack {
                        Text("表示を切り替えるキー").bold()
                        Spacer()
                        if let active = preferences.active {
                            Text("使用中　\(active.label)")
                        } else {
                            Text("未登録")
                        }
                    }
                    HStack {
                        Picker("修飾キー", selection: $preferences.modifiers) {
                            ForEach(Shortcut.Modifiers.allCases, id: \.self) { modifier in
                                Text(verbatim: modifier.label).tag(modifier)
                            }
                        }
                        .labelsHidden().frame(width: 110)
                        Picker("英字", selection: $preferences.letter) {
                            ForEach(Shortcut.letters, id: \.self) { letter in
                                Text(verbatim: String(letter)).tag(letter)
                            }
                        }
                        .labelsHidden().frame(width: 70)
                        Button("適用", action: preferences.apply)
                            .buttonStyle(.borderedProminent)
                            .disabled(preferences.selection == preferences.active)
                        Spacer()
                        Button("初期値に戻す", action: preferences.resetSelection)
                            .buttonStyle(.link)
                    }
                    if let error = preferences.shortcutError { warning(error) }
                    Text("他のアプリと重複しても登録できる場合があります。両方で動作を試してください。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section {
                    login
                    if let error = preferences.loginError { warning(error) }
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("通常幅に戻す", action: app.restore)
                Text("設定を開くと通常幅に戻ります。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                quitButton
            }
            .padding()
        }
    }

    @ViewBuilder private var login: some View {
        switch preferences.login {
        case .notRegistered, .enabled:
            Toggle("ログイン時に起動", isOn: Binding(
                get: { preferences.login == .enabled },
                set: preferences.setLogin
            ))
            .toggleStyle(.switch)
        case .requiresApproval:
            Text("ログイン時の起動は承認待ちです。「一般」の「ログイン項目と機能拡張」で許可してください。")
            HStack {
                Button("システム設定を開く…") { SMAppService.openSystemSettingsLoginItems() }
                Button("登録を解除") { preferences.setLogin(false) }
            }
        case nil:
            Text("ログイン時に起動するには、obake.app から開いてください。")
        default:
            Text("ログイン項目を取得できません。obake.app を手動で開けば切り替えられます。")
        }
    }

    private func warning(_ message: String) -> some View {
        Label {
            Text(verbatim: message)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var guide: some View {
        let tried = app.session.page == .trial
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 58, height: 58)
                        .accessibilityHidden(true)
                    if tried {
                        if folded {
                            Text("左の項目に変化はありましたか？").font(.title2.bold())
                            Text("区切りを広げました。メニューバーを確認してください。")
                        } else {
                            Text("通常幅に戻りました").font(.title2.bold())
                            Text("次からは、お化けの印をクリックして切り替えられます。")
                        }
                        status
                    } else {
                        Text("隠す項目を、左へ。").font(.title2.bold())
                        arrangement
                        Text("⌘ を押しながら、動かせる項目をひとつだけ縦線の左へドラッグします。お化けの印は右に残してください。")
                        Text("画面収録・入力監視・アクセシビリティの許可は不要です。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let active = preferences.active {
                        Text("印をクリックするか、\(active.label) で切り替えます。")
                        if active == Shortcut() && !tried {
                            Text("Control + Option + Command + M")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if let error = preferences.shortcutError {
                        warning(error)
                        Button("キーを設定…", action: app.openPreferences)
                    }
                    Button("アイコンが見えないとき…", action: app.openRecovery)
                        .buttonStyle(.link)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32).padding(.vertical, 20)
            }
            SwiftUI.Divider()
            HStack {
                if tried {
                    Button("変わらないとき", action: app.openGuide)
                    Spacer()
                    if folded {
                        Button("通常幅に戻して完了", action: app.close)
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button("完了", action: app.close).keyboardShortcut(.defaultAction)
                    }
                } else {
                    Button("あとで", action: app.close)
                    Spacer()
                    Button("切り替えを試す", action: app.beginTrial)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
    }

    private var arrangement: some View {
        HStack(spacing: 14) {
            Label("隠す項目", systemImage: "cloud")
            SwiftUI.Divider().frame(height: 22).overlay(.primary)
            Label("残す項目", systemImage: "bell")
            Image("menubar-normal").renderingMode(.template)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.quaternary, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("左から、隠す項目、区切り、残す項目、お化けの切り替えボタン")
    }

    private var recovery: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    status
                    Text("印を押せないときは、Finder で起動中の obake.app をもう一度開いてください。通常幅に戻り、設定が開きます。")
                    if let active = preferences.active {
                        Text("折りたたみ中は \(active.label) でも戻せます。")
                    }
                } header: { Text("1　通常幅に戻す") }
                Section {
                    Text("Finder を手前にするか、ディスプレイの表示領域を広げます。外部ディスプレイがあれば、そちらでも試せます。")
                } header: { Text("2　表示する場所を広げる") }
                Section {
                    Text("⌘ を押しながら、縦線とお化けの印を右へドラッグします。動かせないシステム項目はそのままで構いません。")
                } header: { Text("3　区切りと印を右へ移す") }
            }
            .formStyle(.grouped)
            HStack {
                quitButton
                Spacer()
                Button("設定に戻る", action: app.openPreferences)
                Button("通常幅に戻す", action: app.restore).keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }

    private var quitButton: some View {
        Button("終了", action: app.quit).keyboardShortcut("q")
    }
}
