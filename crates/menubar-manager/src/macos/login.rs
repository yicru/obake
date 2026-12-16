use std::sync::OnceLock;

use objc2_foundation::NSBundle;
use objc2_service_management::{SMAppService, SMAppServiceStatus as Status};

#[derive(Clone, Copy)]
pub(super) enum Login {
    Unbundled,
    Off,
    On,
    Approval,
    Unavailable,
}

pub(super) fn bundled() -> bool {
    static BUNDLED: OnceLock<bool> = OnceLock::new();
    *BUNDLED.get_or_init(|| {
        let bundle = NSBundle::mainBundle();
        bundle.bundlePath().to_string().ends_with(".app") && bundle.bundleIdentifier().is_some()
    })
}

impl Login {
    pub(super) fn current() -> Self {
        if !bundled() {
            return Self::Unbundled;
        }
        // SAFETY: macOS 13 以降の .app 内で自分自身のログイン項目だけを参照する。
        match unsafe { SMAppService::mainAppService().status() } {
            Status::NotRegistered => Self::Off,
            Status::Enabled => Self::On,
            Status::RequiresApproval => Self::Approval,
            _ => Self::Unavailable,
        }
    }

    pub(super) fn description(self) -> (&'static str, Option<&'static str>) {
        match self {
            Self::Off => ("オフ", Some("オンにする")),
            Self::On => ("オン", Some("オフにする")),
            Self::Approval => (
                "承認待ち。システム設定で許可してください。",
                Some("登録を解除"),
            ),
            Self::Unbundled => ("利用するには .app から起動してください。", None),
            Self::Unavailable => (
                "ログイン項目を取得できません。正式な署名（Developer ID）が必要な可能性があります。",
                None,
            ),
        }
    }

    pub(super) fn toggle(self) -> Result<(), String> {
        // SAFETY: 状態取得と同じ mainAppService を、明示操作があった時だけ変更する。
        unsafe {
            match self {
                Self::Off => SMAppService::mainAppService().registerAndReturnError(),
                Self::On | Self::Approval => {
                    SMAppService::mainAppService().unregisterAndReturnError()
                }
                _ => return Ok(()),
            }
        }
        .map_err(|error| error.localizedDescription().to_string())
    }
}

pub(super) fn open_settings() {
    // SAFETY: macOS 13 以降でメインスレッドから呼び出す。
    unsafe { SMAppService::openSystemSettingsLoginItems() }
}
