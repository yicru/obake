//! OS に渡す幅の意図と、登録に成功したショートカットだけを管理する。

#![forbid(unsafe_code)]

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Divider {
    #[default]
    Normal,
    Wide,
}

impl Divider {
    #[inline]
    pub const fn toggle(self) -> Self {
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

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u8)]
enum ModifierId {
    ControlOptionCommand = 0,
    ControlCommand = 1,
    OptionCommand = 2,
    ShiftCommand = 3,
    ControlShift = 4,
    ControlOption = 5,
}

impl ModifierId {
    #[inline]
    const fn from_index(index: usize) -> Option<Self> {
        match index {
            0 => Some(Self::ControlOptionCommand),
            1 => Some(Self::ControlCommand),
            2 => Some(Self::OptionCommand),
            3 => Some(Self::ShiftCommand),
            4 => Some(Self::ControlShift),
            5 => Some(Self::ControlOption),
            _ => None,
        }
    }

    #[inline]
    const fn index(self) -> usize {
        self as usize
    }
}

macro_rules! shortcut_row {
    ($prefix:literal, $sep:literal) => {
        [
            concat!($prefix, $sep, "A"),
            concat!($prefix, $sep, "B"),
            concat!($prefix, $sep, "C"),
            concat!($prefix, $sep, "D"),
            concat!($prefix, $sep, "E"),
            concat!($prefix, $sep, "F"),
            concat!($prefix, $sep, "G"),
            concat!($prefix, $sep, "H"),
            concat!($prefix, $sep, "I"),
            concat!($prefix, $sep, "J"),
            concat!($prefix, $sep, "K"),
            concat!($prefix, $sep, "L"),
            concat!($prefix, $sep, "M"),
            concat!($prefix, $sep, "N"),
            concat!($prefix, $sep, "O"),
            concat!($prefix, $sep, "P"),
            concat!($prefix, $sep, "Q"),
            concat!($prefix, $sep, "R"),
            concat!($prefix, $sep, "S"),
            concat!($prefix, $sep, "T"),
            concat!($prefix, $sep, "U"),
            concat!($prefix, $sep, "V"),
            concat!($prefix, $sep, "W"),
            concat!($prefix, $sep, "X"),
            concat!($prefix, $sep, "Y"),
            concat!($prefix, $sep, "Z"),
        ]
    };
}

const VALUE_TABLE: [[&str; 26]; 6] = [
    shortcut_row!("Ctrl+Alt+Cmd", "+"),
    shortcut_row!("Ctrl+Cmd", "+"),
    shortcut_row!("Alt+Cmd", "+"),
    shortcut_row!("Shift+Cmd", "+"),
    shortcut_row!("Ctrl+Shift", "+"),
    shortcut_row!("Ctrl+Alt", "+"),
];

const LABEL_TABLE: [[&str; 26]; 6] = [
    shortcut_row!("⌃ ⌥ ⌘", " "),
    shortcut_row!("⌃ ⌘", " "),
    shortcut_row!("⌥ ⌘", " "),
    shortcut_row!("⇧ ⌘", " "),
    shortcut_row!("⌃ ⇧", " "),
    shortcut_row!("⌃ ⌥", " "),
];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Shortcut {
    modifier: ModifierId,
    letter_index: u8,
}

impl Default for Shortcut {
    #[inline]
    fn default() -> Self {
        Self {
            modifier: ModifierId::ControlOptionCommand,
            letter_index: b'M' - b'A',
        }
    }
}

impl Shortcut {
    #[inline]
    pub const fn new(modifier: usize, key: char) -> Option<Self> {
        let Some(modifier) = ModifierId::from_index(modifier) else {
            return None;
        };
        if !key.is_ascii_uppercase() {
            return None;
        }
        Some(Self {
            modifier,
            letter_index: (key as u8) - b'A',
        })
    }

    #[inline]
    pub fn from_saved(value: &str) -> Option<Self> {
        let [prefix @ .., b'+', key] = value.as_bytes() else {
            return None;
        };
        if !key.is_ascii_uppercase() {
            return None;
        }
        let modifier = match prefix {
            b"Ctrl+Alt+Cmd" => ModifierId::ControlOptionCommand,
            b"Ctrl+Cmd" => ModifierId::ControlCommand,
            b"Alt+Cmd" => ModifierId::OptionCommand,
            b"Shift+Cmd" => ModifierId::ShiftCommand,
            b"Ctrl+Shift" => ModifierId::ControlShift,
            b"Ctrl+Alt" => ModifierId::ControlOption,
            _ => return None,
        };
        Some(Self {
            modifier,
            letter_index: key - b'A',
        })
    }

    /// ゼロアロケーションで保存・登録用表記を返す。
    #[inline]
    pub const fn value_str(self) -> &'static str {
        VALUE_TABLE[self.modifier.index()][self.letter_index as usize]
    }

    /// ゼロアロケーションで表示用ラベルを返す。
    #[inline]
    pub const fn label_str(self) -> &'static str {
        LABEL_TABLE[self.modifier.index()][self.letter_index as usize]
    }

    #[inline]
    pub fn value(self) -> String {
        self.value_str().to_owned()
    }

    #[inline]
    pub fn label(self) -> String {
        self.label_str().to_owned()
    }

    #[inline]
    pub const fn indices(self) -> (usize, usize) {
        (self.modifier.index(), self.letter_index as usize)
    }
}

#[derive(Default)]
pub struct Shortcuts {
    active: Option<Shortcut>,
}

impl Shortcuts {
    #[inline]
    pub const fn active(&self) -> Option<Shortcut> {
        self.active
    }

    /// 新しい登録が成功した場合だけ、解除できる古いキーを返す。
    #[inline]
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
        assert_eq!(Shortcut::default().value_str(), "Ctrl+Alt+Cmd+M");
        assert_eq!(Shortcut::default().label_str(), "⌃ ⌥ ⌘ M");
        for (modifier, &(saved_prefix, label_prefix)) in MODIFIERS.iter().enumerate() {
            for (index, key) in ('A'..='Z').enumerate() {
                let choice = Shortcut::new(modifier, key).unwrap();
                assert_eq!(choice.indices(), (modifier, index));
                assert_eq!(choice.value_str(), format!("{saved_prefix}+{key}"));
                assert_eq!(choice.label_str(), format!("{label_prefix} {key}"));
                assert_eq!(choice.value(), choice.value_str());
                assert_eq!(choice.label(), choice.label_str());
                assert_eq!(Shortcut::from_saved(choice.value_str()), Some(choice));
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
            "Ctrl+Cmd+",
            "Ctrl+Alt+Cmd+m",
            "Ctrl+Alt+Cmd+Ｍ",
            "Ctrl+Cmd++K",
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

    #[test]
    fn reset_after_a_conflict_keeps_the_active_key_until_registration_succeeds() {
        let mut keys = Shortcuts::default();
        let alternative = Shortcut::from_saved("Ctrl+Alt+Cmd+O").unwrap();
        let default = Shortcut::default();
        keys.change(alternative, |_| Ok::<_, ()>(())).unwrap();
        assert_eq!(keys.change(default, |_| Err("busy")), Err("busy"));
        assert_eq!(keys.active(), Some(alternative));
        assert_eq!(
            keys.change(default, |_| Ok::<_, ()>(())),
            Ok(Some(alternative))
        );
        assert_eq!(keys.active(), Some(default));
    }

    #[test]
    fn compact_memory_layout() {
        assert_eq!(std::mem::size_of::<Shortcut>(), 2);
        assert_eq!(std::mem::size_of::<Option<Shortcut>>(), 2);
        assert_eq!(std::mem::size_of::<Shortcuts>(), 2);
        assert_eq!(std::mem::size_of::<Divider>(), 1);
    }
}
