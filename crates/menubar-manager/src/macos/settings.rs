use menubar_core::{Divider, MODIFIERS, Shortcut};
use objc2::rc::Retained;
use objc2::runtime::Sel;
use objc2::{MainThreadOnly, sel};
use objc2_app_kit::{
    NSApplication, NSBackingStoreType, NSButton, NSFont, NSPopUpButton, NSTextField, NSWindow,
    NSWindowStyleMask,
};
use objc2_foundation::{NSPoint, NSRect, NSSize, NSString, ns_string};

use super::{Controller, login::Login};

pub(super) struct Settings {
    window: Retained<NSWindow>,
    modifiers: Retained<NSPopUpButton>,
    letters: Retained<NSPopUpButton>,
    shortcut_status: Retained<NSTextField>,
    login_status: Retained<NSTextField>,
    login_button: Retained<NSButton>,
    divider_status: Retained<NSTextField>,
}

fn rect(x: f64, y: f64, width: f64, height: f64) -> NSRect {
    NSRect::new(NSPoint::new(x, y), NSSize::new(width, height))
}

impl Settings {
    pub(super) fn new(controller: &Controller) -> Self {
        let mtm = controller.mtm();
        // SAFETY: メインスレッドで作成し、閉じても Rust 側の強参照が残る。
        let window = unsafe {
            let window = NSWindow::initWithContentRect_styleMask_backing_defer(
                NSWindow::alloc(mtm),
                rect(0., 0., 500., 488.),
                NSWindowStyleMask::Titled | NSWindowStyleMask::Closable,
                NSBackingStoreType::Buffered,
                false,
            );
            window.setReleasedWhenClosed(false);
            window
        };
        window.setTitle(ns_string!("menubar-manager の設定"));
        let view = window.contentView().expect("new window has a content view");
        let label = |text: &str, y, height| {
            let label = NSTextField::wrappingLabelWithString(&NSString::from_str(text), mtm);
            label.setFrame(rect(24., y, 452., height));
            view.addSubview(&label);
            label
        };
        let heading = |text: &str, y| {
            label(text, y, 22.).setFont(Some(&NSFont::boldSystemFontOfSize(14.)));
        };
        let button = |title: &str, action: Sel, x, y, width| {
            // SAFETY: 下のセレクタはすべて Controller に実装した単引数アクション。
            let button = unsafe {
                NSButton::buttonWithTitle_target_action(
                    &NSString::from_str(title),
                    Some(controller),
                    Some(action),
                    mtm,
                )
            };
            button.setFrame(rect(x, y, width, 32.));
            view.addSubview(&button);
            button
        };

        heading("メニューバーの並べ方", 446.);
        label(
            "⌘ ドラッグで「隠す項目 → | → 残す項目 → MB」の順に並べます。\nMB のクリックで表示を切り替え、右クリックで設定を開けます。\n見えないときは外部画面で MB を右に移動してください。\nFinder でアプリを開き直すと通常幅に戻り、この画面が開きます。",
            366.,
            78.,
        );

        heading("表示を切り替えるショートカット", 334.);
        label("他アプリとの重複を検出できない場合があります。", 310., 22.);
        let popup = |x, width| {
            let popup = NSPopUpButton::initWithFrame_pullsDown(
                NSPopUpButton::alloc(mtm),
                rect(x, 272., width, 32.),
                false,
            );
            view.addSubview(&popup);
            popup
        };
        let modifiers = popup(20., 148.);
        for (_, symbol) in MODIFIERS {
            modifiers.addItemWithTitle(&NSString::from_str(symbol));
        }
        let letters = popup(173., 78.);
        const LETTERS: [&str; 26] = [
            "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q",
            "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
        ];
        for letter in LETTERS {
            letters.addItemWithTitle(&NSString::from_str(letter));
        }
        button("適用", sel!(saveShortcut:), 257., 272., 90.);
        let shortcut_status = label("", 210., 60.);

        heading("ログイン時に起動", 185.);
        let login_button = button("オンにする", sel!(toggleLogin:), 20., 147., 140.);
        button(
            "システム設定を開く…",
            sel!(loginSettings:),
            166.,
            147.,
            175.,
        );
        let login_status = label("", 87., 58.);
        let divider_status = label("", 58., 22.);
        button("通常幅に戻す", sel!(restoreDivider:), 20., 18., 140.);
        button("アプリを終了", sel!(quitManager:), 344., 18., 136.);

        Self {
            window,
            modifiers,
            letters,
            shortcut_status,
            login_status,
            login_button,
            divider_status,
        }
    }

    pub(super) fn show(&self) {
        if !self.window.isVisible() {
            self.window.center();
        }
        NSApplication::sharedApplication(self.window.mtm()).activate();
        self.window.makeKeyAndOrderFront(None);
    }

    pub(super) fn selected(&self) -> Option<Shortcut> {
        let letter_index: u8 = self.letters.indexOfSelectedItem().try_into().ok()?;
        if letter_index >= 26 {
            return None;
        }
        let key = (b'A' + letter_index) as char;
        Shortcut::new(self.modifiers.indexOfSelectedItem().try_into().ok()?, key)
    }

    pub(super) fn select(&self, shortcut: Shortcut) {
        let (modifier, letter) = shortcut.indices();
        self.modifiers.selectItemAtIndex(modifier as isize);
        self.letters.selectItemAtIndex(letter as isize);
    }

    pub(super) fn set_shortcut(&self, active: Option<Shortcut>, error: Option<String>) {
        let current = active.map(Shortcut::label_str).unwrap_or("未登録");
        let message = format!("使用中のキー　{current}\n{}", error.unwrap_or_default());
        self.shortcut_status
            .setStringValue(&NSString::from_str(&message));
    }

    pub(super) fn refresh_login(&self, error: Option<String>) {
        let (status, action) = Login::current().description();
        self.login_button.setEnabled(action.is_some());
        self.login_button
            .setTitle(&NSString::from_str(action.unwrap_or("利用できません")));
        let text = format!("{status}\n{}", error.unwrap_or_default());
        self.login_status.setStringValue(&NSString::from_str(&text));
    }

    pub(super) fn set_divider(&self, divider: Divider) {
        self.divider_status.setStringValue(match divider {
            Divider::Normal => ns_string!("区切りは通常幅です。"),
            Divider::Wide => ns_string!("区切りを広げています。"),
        });
    }
}
