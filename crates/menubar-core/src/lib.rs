//! 区切り幅の実機テスト用。画面上の他の項目が隠れたかどうかは推測しない。

#![forbid(unsafe_code)]

use std::time::{Duration, Instant};

pub const TRIAL_DURATION: Duration = Duration::from_secs(10);

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Divider {
    #[default]
    Normal,
    WideUntil(Instant),
}

impl Divider {
    pub fn toggle(self, now: Instant) -> Self {
        match self {
            Self::Normal => Self::WideUntil(now + TRIAL_DURATION),
            Self::WideUntil(_) => Self::Normal,
        }
    }

    /// 手動で戻してから再試行した場合、前回のタイマーで幅を戻さない。
    pub fn on_timeout(self, now: Instant) -> Self {
        match self {
            Self::WideUntil(deadline) if now >= deadline => Self::Normal,
            _ => self,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn starts_normal_and_can_be_restored_manually() {
        let start = Instant::now();
        let initial = Divider::default();
        assert_eq!(initial, Divider::Normal);
        let wide = initial.toggle(start);
        assert_eq!(wide, Divider::WideUntil(start + TRIAL_DURATION));
        assert_eq!(wide.toggle(start), Divider::Normal);
        assert_eq!(Divider::Normal.on_timeout(start + TRIAL_DURATION), initial);
    }

    #[test]
    fn restores_at_or_after_the_deadline() {
        let start = Instant::now();
        let wide = Divider::Normal.toggle(start);
        let deadline = start + TRIAL_DURATION;
        assert_eq!(wide.on_timeout(deadline), Divider::Normal);
        assert_eq!(
            wide.on_timeout(deadline + Duration::from_secs(1)),
            Divider::Normal
        );
    }

    #[test]
    fn stale_timeout_does_not_shorten_a_second_trial() {
        let start = Instant::now();
        let retry = start + Duration::from_secs(1);
        let second = Divider::Normal.toggle(start).toggle(retry).toggle(retry);
        assert_eq!(second.on_timeout(start + TRIAL_DURATION), second);
        assert_eq!(second.on_timeout(retry + TRIAL_DURATION), Divider::Normal);
    }
}
