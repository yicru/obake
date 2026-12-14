//! OS に渡す幅の意図と、登録に成功したショートカットだけを管理する。

#![forbid(unsafe_code)]

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Divider {
    #[default]
    Normal,
    Wide,
}

impl Divider {
    pub fn toggle(self) -> Self {
        match self {
            Self::Normal => Self::Wide,
            Self::Wide => Self::Normal,
        }
    }
}

// 左が保存・登録用の表記、右が設定画面の表示。通常キー以外は登録しない。
pub const MODIFIERS: &[(&str, &str)] = &[
    ("Ctrl+Alt+Cmd", "⌃ ⌥ ⌘"),
    ("Ctrl+Cmd", "⌃ ⌘"),
    ("Alt+Cmd", "⌥ ⌘"),
    ("Shift+Cmd", "⇧ ⌘"),
    ("Ctrl+Shift", "⌃ ⇧"),
    ("Ctrl+Alt", "⌃ ⌥"),
];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Shortcut {
    modifier: usize,
    key: char,
}

impl Default for Shortcut {
    fn default() -> Self {
        Self {
            modifier: 0,
            key: 'M',
        }
    }
}

impl Shortcut {
    pub fn new(modifier: usize, key: char) -> Option<Self> {
        (modifier < MODIFIERS.len() && key.is_ascii_uppercase()).then_some(Self { modifier, key })
    }

    pub fn from_saved(value: &str) -> Option<Self> {
        let (prefix, key) = value.rsplit_once('+')?;
        let modifier = MODIFIERS.iter().position(|(name, _)| *name == prefix)?;
        Self::new(modifier, key.parse().ok()?)
    }

    pub fn value(self) -> String {
        format!("{}+{}", MODIFIERS[self.modifier].0, self.key)
    }

    pub fn label(self) -> String {
        format!("{} {}", MODIFIERS[self.modifier].1, self.key)
    }

    pub fn indices(self) -> (usize, usize) {
        (self.modifier, self.key as usize - 'A' as usize)
    }
}

#[derive(Default)]
pub struct Shortcuts {
    active: Option<Shortcut>,
}

impl Shortcuts {
    pub fn active(&self) -> Option<Shortcut> {
        self.active
    }

    /// 新しい登録が成功した場合だけ、解除できる古いキーを返す。
    pub fn change<E>(
        &mut self,
        next: Shortcut,
        register: impl FnOnce(Shortcut) -> Result<(), E>,
    ) -> Result<Option<Shortcut>, E> {
        if self.active == Some(next) {
            return Ok(None);
        }
        register(next)?;
        Ok(self.active.replace(next))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn starts_open_and_alternates_without_a_timer() {
        assert_eq!(Divider::default(), Divider::Normal);
        assert_eq!(Divider::Normal.toggle(), Divider::Wide);
        assert_eq!(Divider::Wide.toggle(), Divider::Normal);
    }

    #[test]
    fn every_menu_choice_round_trips() {
        assert_eq!(Shortcut::default().value(), "Ctrl+Alt+Cmd+M");
        for modifier in 0..MODIFIERS.len() {
            for (index, key) in ('A'..='Z').enumerate() {
                let choice = Shortcut::new(modifier, key).unwrap();
                assert_eq!(choice.indices(), (modifier, index));
                assert_eq!(Shortcut::from_saved(&choice.value()), Some(choice));
            }
        }
    }

    #[test]
    fn rejects_unmodified_and_non_letter_keys_in_preferences() {
        for value in [
            "",
            "M",
            "Cmd+M",
            "Ctrl+Alt+MediaPlayPause",
            "Ctrl+Cmd+AA",
            "Ctrl+Cmd+1",
        ] {
            assert_eq!(Shortcut::from_saved(value), None);
        }
        assert!(Shortcut::new(MODIFIERS.len(), 'A').is_none());
    }

    #[test]
    fn failures_leave_the_previous_binding_intact() {
        let mut keys = Shortcuts::default();
        let first = Shortcut::default();
        let other = Shortcut::new(1, 'K').unwrap();
        assert_eq!(keys.change(first, |_| Err("busy")), Err("busy"));
        assert_eq!(keys.active(), None);
        assert_eq!(keys.change(first, |_| Ok::<_, ()>(())), Ok(None));
        assert_eq!(keys.change(other, |_| Err("busy")), Err("busy"));
        assert_eq!(keys.active(), Some(first));
        assert_eq!(keys.change(first, |_| Err("duplicate")), Ok(None));
        assert_eq!(keys.change(other, |_| Ok::<_, ()>(())), Ok(Some(first)));
        assert_eq!(keys.active(), Some(other));
    }
}
