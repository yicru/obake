#[cfg(target_os = "macos")]
mod macos;

#[cfg(any(target_os = "macos", test))]
fn check_accessory_mode(changed: bool, is_accessory: bool) -> Result<(), &'static str> {
    // LSUIElement で既に Accessory の場合、変更要求が false を返すことがある。
    if changed || is_accessory {
        Ok(())
    } else {
        Err("常駐モードに切り替えられません")
    }
}

#[cfg(target_os = "macos")]
fn main() -> Result<(), &'static str> {
    objc2::rc::autoreleasepool(|_| macos::run())
}

#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!(
        "menubar-manager は macOS 26 以降用です。ロジックの確認には cargo test を使ってください。"
    );
}

#[cfg(test)]
mod tests {
    use super::check_accessory_mode;

    #[test]
    fn bundled_app_already_in_accessory_mode_can_start() {
        assert_eq!(check_accessory_mode(false, true), Ok(()));
    }

    #[test]
    fn standalone_binary_can_switch_to_accessory_mode() {
        assert_eq!(check_accessory_mode(true, true), Ok(()));
        assert_eq!(check_accessory_mode(true, false), Ok(()));
    }

    #[test]
    fn failed_switch_outside_accessory_mode_still_stops_startup() {
        assert_eq!(
            check_accessory_mode(false, false),
            Err("常駐モードに切り替えられません")
        );
    }
}
