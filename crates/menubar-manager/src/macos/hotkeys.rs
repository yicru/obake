use global_hotkey::{Error, GlobalHotKeyEvent, GlobalHotKeyManager, HotKeyState, hotkey::HotKey};
use menubar_core::{Shortcut, Shortcuts};
use objc2::runtime::AnyObject;
use objc2_app_kit::NSApplication;
use objc2_foundation::{MainThreadMarker, NSString, NSUserDefaults, ns_string};

use super::Controller;

#[derive(Default)]
pub(super) struct Hotkeys {
    manager: Option<GlobalHotKeyManager>,
    bindings: Shortcuts,
}

fn parse(key: Shortcut) -> Result<HotKey, String> {
    key.value().parse().map_err(|_| "未対応のキーです".into())
}

pub(super) fn preference() -> Shortcut {
    NSUserDefaults::standardUserDefaults()
        .stringForKey(ns_string!("ToggleShortcut"))
        .and_then(|value| Shortcut::from_saved(&value.to_string()))
        .unwrap_or_default()
}

impl Hotkeys {
    pub(super) fn active(&self) -> Option<Shortcut> {
        self.bindings.active()
    }

    pub(super) fn apply(&mut self, next: Shortcut) -> Result<(), String> {
        let manager = match &mut self.manager {
            Some(manager) => manager,
            slot @ None => slot.insert(
                GlobalHotKeyManager::new()
                    .map_err(|e| format!("キー登録の初期化に失敗しました（{e}）"))?,
            ),
        };
        let previous = self.bindings.change(next, |key| {
            manager.register(parse(key)?).map_err(|e| match e {
                Error::AlreadyRegistered(_) => {
                    format!("{} は使用中です。別のキーを選んでください。", key.label())
                }
                other => format!("登録できませんでした（{other}）"),
            })
        })?;

        // SAFETY: NSString は UserDefaults が受け付けるプロパティリスト型。
        unsafe {
            NSUserDefaults::standardUserDefaults().setObject_forKey(
                Some(&NSString::from_str(&next.value())),
                ns_string!("ToggleShortcut"),
            );
        }
        if let Some(key) = previous {
            manager.unregister(parse(key)?).map_err(|_| {
                "以前のキーを解放できません。アプリを再起動してください。".to_string()
            })?;
        }
        Ok(())
    }
}

pub(super) fn install_handler() {
    // 通常キーの登録通知はメインループで届く。長押しの反復とキー解放を切替に使わない。
    GlobalHotKeyEvent::set_event_handler(Some(|event: GlobalHotKeyEvent| {
        if event.state != HotKeyState::Pressed {
            return;
        }
        let Some(mtm) = MainThreadMarker::new() else {
            return;
        };
        let Some(delegate) = NSApplication::sharedApplication(mtm).delegate() else {
            return;
        };
        let object: &AnyObject = (*delegate).as_ref();
        if let Some(controller) = object.downcast_ref::<Controller>() {
            let active = controller.active_shortcut().and_then(|key| parse(key).ok());
            if active.is_some_and(|key| key.id() == event.id) {
                controller.toggle();
            }
        }
    }));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_supported_combinations_are_non_repeating_normal_keys() {
        for index in 0..menubar_core::MODIFIERS.len() {
            for key in 'A'..='Z' {
                let key = parse(Shortcut::new(index, key).unwrap()).unwrap();
                assert!(!key.repeat);
                assert!(!key.mods.is_empty());
            }
        }
    }
}
