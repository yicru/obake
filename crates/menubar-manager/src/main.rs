#[cfg(target_os = "macos")]
mod macos;

#[cfg(target_os = "macos")]
fn main() -> Result<(), &'static str> {
    objc2::rc::autoreleasepool(|_| macos::run())
}

#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!(
        "メニューバーの実機テストは macOS 専用です。ロジックの確認には cargo test を使ってください。"
    );
}
