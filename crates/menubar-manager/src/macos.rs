use std::cell::Cell;
use std::time::Instant;

use menubar_core::{Divider, TRIAL_DURATION};
use objc2::rc::Retained;
use objc2::runtime::AnyObject;
use objc2::{DefinedClass, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSApplicationActivationPolicy, NSMenu, NSMenuItem, NSStatusBar, NSStatusItem,
    NSVariableStatusItemLength,
};
use objc2_foundation::{MainThreadMarker, NSObject, NSString, NSTimer, ns_string};

// 実験値。AppKit がこの幅を確保するかは実機で確認する。
const TRIAL_WIDTH_POINTS: f64 = 8192.0;

struct Controls {
    divider: Retained<NSStatusItem>,
    toggle: Retained<NSMenuItem>,
    state: Cell<Divider>,
}

define_class!(
    // SAFETY: NSObject に追加の継承条件はなく、UI と状態はメインスレッドでのみ扱う。
    #[unsafe(super = NSObject)]
    #[thread_kind = MainThreadOnly]
    #[name = "MenubarManagerTrialController"]
    #[ivars = Controls]
    struct Controller;

    impl Controller {
        // SAFETY: NSMenuItem のアクションは送信元を一つ受け取り、値を返さない。
        #[unsafe(method(toggleDivider:))]
        fn toggle(&self, _sender: &AnyObject) {
            let next = self.ivars().state.get().toggle(Instant::now());
            if matches!(next, Divider::WideUntil(_)) {
                // SAFETY: メインループの単発タイマーがこのオブジェクトを保持し、
                // 下の restoreDivider: にタイマー自身を渡す。
                unsafe {
                    NSTimer::scheduledTimerWithTimeInterval_target_selector_userInfo_repeats(
                        TRIAL_DURATION.as_secs_f64(),
                        self,
                        sel!(restoreDivider:),
                        None,
                        false,
                    );
                }
            }
            self.apply(next);
        }

        // SAFETY: 上で登録した NSTimer のコールバックのシグネチャに一致する。
        #[unsafe(method(restoreDivider:))]
        fn restore(&self, _timer: &NSTimer) {
            let current = self.ivars().state.get();
            let next = current.on_timeout(Instant::now());
            if next != current {
                self.apply(next);
            }
        }
    }
);

impl Controller {
    fn apply(&self, state: Divider) {
        let controls = self.ivars();
        controls.state.set(state);
        let (width, title) = match state {
            Divider::Normal => (
                NSVariableStatusItemLength,
                ns_string!("区切りを一時的に広げる"),
            ),
            Divider::WideUntil(_) => (TRIAL_WIDTH_POINTS, ns_string!("区切りを戻す")),
        };
        controls.divider.setLength(width);
        controls.toggle.setTitle(title);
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
    let mtm = MainThreadMarker::new().ok_or("メインスレッドで起動してください")?;
    let app = NSApplication::sharedApplication(mtm);
    if !app.setActivationPolicy(NSApplicationActivationPolicy::Accessory) {
        return Err("常駐モードに切り替えられません");
    }

    let button = status_item(mtm, ns_string!("ManagerControl"), ns_string!("MB"))?;
    let divider = status_item(mtm, ns_string!("ManagerDivider"), ns_string!("|"))?;
    let menu = NSMenu::new(mtm);
    let toggle = NSMenuItem::new(mtm);
    let allocated = Controller::alloc(mtm).set_ivars(Controls {
        divider,
        toggle: toggle.clone(),
        state: Cell::default(),
    });
    // SAFETY: 初期化済みの Rust フィールドを持つ NSObject の init を一度だけ呼ぶ。
    let controller: Retained<Controller> = unsafe { msg_send![super(allocated), init] };
    controller.apply(Divider::Normal);

    // SAFETY: 両方のターゲットは run 中保持され、対応するアクションを実装する。
    unsafe {
        toggle.setTarget(Some(&controller));
        toggle.setAction(Some(sel!(toggleDivider:)));
        menu.addItem(&toggle);
        let quit = menu.addItemWithTitle_action_keyEquivalent(
            ns_string!("終了"),
            Some(sel!(terminate:)),
            ns_string!("q"),
        );
        quit.setTarget(Some(&app));
    }
    button.setMenu(Some(&menu));
    app.run();
    Ok(())
}
