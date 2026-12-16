mod hotkeys;
mod login;
mod settings;

use std::cell::{Cell, OnceCell, RefCell};

use menubar_core::{Divider, Shortcut};
use objc2::rc::Retained;
use objc2::runtime::{AnyObject, ProtocolObject};
use objc2::{DefinedClass, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSApplicationActivationPolicy, NSApplicationDelegate, NSEventMask,
    NSEventModifierFlags, NSEventType, NSMenu, NSStatusBar, NSStatusBarButton, NSStatusItem,
    NSVariableStatusItemLength,
};
use objc2_foundation::{
    MainThreadMarker, NSNotification, NSObject, NSObjectProtocol, NSString, NSUserDefaults,
    ns_string,
};

use hotkeys::Hotkeys;
use login::Login;
use settings::Settings;

// macOS 26.6.2 で 8,192 pt の要求が 5,002 pt に制限された。上限は OS の仕様ではない。
const WIDE_POINTS: f64 = 5000.0;

struct Controls {
    divider: Retained<NSStatusItem>,
    state: Cell<Divider>,
    applied: Cell<bool>,
    active_hotkey_id: Cell<Option<u32>>,
    hotkeys: RefCell<Hotkeys>,
    menu: Retained<NSMenu>,
    settings: OnceCell<Settings>,
}

define_class!(
    // SAFETY: NSObject に追加の継承条件はなく、UI と状態はメインスレッドでのみ扱う。
    #[unsafe(super = NSObject)]
    #[thread_kind = MainThreadOnly]
    #[name = "MenubarManagerController"]
    #[ivars = Controls]
    struct Controller;

    // SAFETY: NSObject の標準実装を使う。
    unsafe impl NSObjectProtocol for Controller {}

    // SAFETY: NSApplicationDelegate のシグネチャに従いメインスレッドで処理する。
    unsafe impl NSApplicationDelegate for Controller {
        #[unsafe(method(applicationDidFinishLaunching:))]
        fn did_launch(&self, _notification: &NSNotification) {
            self.apply(Divider::Normal);
            hotkeys::install_handler();
            let result = self.apply_hotkey(hotkeys::preference());
            let defaults = NSUserDefaults::standardUserDefaults();
            let seen = ns_string!("HasSeenSetup");
            if result.is_err() || !defaults.boolForKey(seen) || !login::bundled() {
                self.show_settings();
                self.settings().set_shortcut(self.active_shortcut(), result.err());
                defaults.setBool_forKey(true, seen);
            }
        }

        #[unsafe(method(applicationShouldHandleReopen:hasVisibleWindows:))]
        fn reopen(&self, _app: &NSApplication, _has_windows: bool) -> bool {
            self.show_settings();
            false
        }

        #[unsafe(method(applicationDidBecomeActive:))]
        fn became_active(&self, _notification: &NSNotification) {
            if let Some(settings) = self.ivars().settings.get() {
                settings.refresh_login(None);
            }
        }

        #[unsafe(method(applicationDidChangeScreenParameters:))]
        fn screen_changed(&self, _notification: &NSNotification) {
            self.apply(Divider::Normal);
        }

        #[unsafe(method(applicationWillTerminate:))]
        fn terminating(&self, _notification: &NSNotification) {
            self.apply(Divider::Normal);
        }
    }

    impl Controller {
        // SAFETY: MB ボタンと下のメニュー・設定画面が送信元の単引数アクション。
        #[unsafe(method(clickManager:))]
        fn click(&self, sender: &NSStatusBarButton) {
            if let Some(event) = NSApplication::sharedApplication(self.mtm()).currentEvent()
                && (event.r#type() == NSEventType::RightMouseUp
                    || event.modifierFlags().contains(NSEventModifierFlags::Control))
            {
                NSMenu::popUpContextMenu_withEvent_forView(&self.ivars().menu, &event, sender);
                return;
            }
            self.toggle();
        }

        #[unsafe(method(openSettings:))]
        fn open_settings(&self, _sender: &AnyObject) {
            self.show_settings();
        }

        #[unsafe(method(restoreDivider:))]
        fn restore(&self, _sender: &AnyObject) {
            self.apply(Divider::Normal);
        }

        #[unsafe(method(saveShortcut:))]
        fn save_shortcut(&self, _sender: &AnyObject) {
            let settings = self.settings();
            if let Some(next) = settings.selected() {
                let result = self.apply_hotkey(next);
                settings.set_shortcut(self.active_shortcut(), result.err());
            }
        }

        #[unsafe(method(toggleLogin:))]
        fn toggle_login(&self, _sender: &AnyObject) {
            let result = Login::current().toggle();
            self.settings().refresh_login(result.err());
        }

        #[unsafe(method(loginSettings:))]
        fn login_settings(&self, _sender: &AnyObject) {
            login::open_settings();
        }

        #[unsafe(method(quitManager:))]
        fn quit(&self, _sender: &AnyObject) {
            NSApplication::sharedApplication(self.mtm()).terminate(None);
        }
    }
);

impl Controller {
    fn active_shortcut(&self) -> Option<Shortcut> {
        self.ivars().hotkeys.try_borrow().ok()?.active()
    }

    fn active_hotkey_id(&self) -> Option<u32> {
        self.ivars().active_hotkey_id.get()
    }

    fn apply_hotkey(&self, next: Shortcut) -> Result<(), String> {
        let mut hotkeys = self.ivars().hotkeys.borrow_mut();
        let result = hotkeys.apply(next);
        self.ivars().active_hotkey_id.set(hotkeys.active_id());
        result
    }

    fn settings(&self) -> &Settings {
        self.ivars().settings.get_or_init(|| {
            let settings = Settings::new(self);
            settings.select(hotkeys::preference());
            settings.set_shortcut(self.active_shortcut(), None);
            settings
        })
    }

    fn show_settings(&self) {
        self.apply(Divider::Normal);
        let settings = self.settings();
        settings.set_divider(Divider::Normal);
        settings.refresh_login(None);
        settings.show();
    }

    fn toggle(&self) {
        self.apply(self.ivars().state.get().toggle());
    }

    fn apply(&self, state: Divider) {
        let controls = self.ivars();
        if controls.applied.get() && controls.state.get() == state {
            return;
        }
        controls.applied.set(true);
        controls.state.set(state);
        controls.divider.setLength(match state {
            Divider::Normal => NSVariableStatusItemLength,
            Divider::Wide => WIDE_POINTS,
        });
        if let Some(settings) = controls.settings.get() {
            settings.set_divider(state);
        }
    }
}

fn status_item(
    mtm: MainThreadMarker,
    name: &NSString,
    label: &NSString,
) -> Result<Retained<NSStatusItem>, &'static str> {
    let item = NSStatusBar::systemStatusBar().statusItemWithLength(NSVariableStatusItemLength);
    item.setAutosaveName(Some(name));
    item.button(mtm)
        .ok_or("ステータスボタンを取得できません")?
        .setTitle(label);
    Ok(item)
}

pub fn run() -> Result<(), &'static str> {
    if !objc2::available!(macos = 26.0) {
        return Err("macOS 26 以降が必要です");
    }
    let mtm = MainThreadMarker::new().ok_or("メインスレッドで起動してください")?;
    let app = NSApplication::sharedApplication(mtm);
    let accessory = NSApplicationActivationPolicy::Accessory;
    let changed = app.setActivationPolicy(accessory);
    crate::check_accessory_mode(changed, app.activationPolicy() == accessory)?;

    let control = status_item(mtm, ns_string!("ManagerControl"), ns_string!("MB"))?;
    let divider = status_item(mtm, ns_string!("ManagerDivider"), ns_string!("|"))?;
    let button = control.button(mtm).ok_or("操作ボタンを取得できません")?;
    let menu = NSMenu::new(mtm);
    let allocated = Controller::alloc(mtm).set_ivars(Controls {
        divider,
        state: Cell::default(),
        applied: Cell::new(false),
        active_hotkey_id: Cell::new(None),
        hotkeys: RefCell::default(),
        menu: menu.clone(),
        settings: OnceCell::new(),
    });
    // SAFETY: Rust フィールドの設定後に NSObject の init を一度だけ呼ぶ。
    let controller: Retained<Controller> = unsafe { msg_send![super(allocated), init] };
    app.setDelegate(Some(ProtocolObject::from_ref(&*controller)));
    button.setToolTip(Some(ns_string!("クリックで表示切替、右クリックで設定")));
    button.sendActionOn(NSEventMask::LeftMouseUp | NSEventMask::RightMouseUp);
    // SAFETY: controller は run 中保持され、全セレクタの送信元と型が一致する。
    unsafe {
        button.setTarget(Some(&controller));
        button.setAction(Some(sel!(clickManager:)));
        for (title, action) in [
            (ns_string!("再表示"), sel!(restoreDivider:)),
            (ns_string!("設定…"), sel!(openSettings:)),
            (ns_string!("終了"), sel!(quitManager:)),
        ] {
            let item =
                menu.addItemWithTitle_action_keyEquivalent(title, Some(action), ns_string!(""));
            item.setTarget(Some(&controller));
        }
    }
    app.run();
    Ok(())
}
