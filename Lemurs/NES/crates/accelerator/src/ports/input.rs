//! One picture of input. Mirrors `Ports/Input.lean`.

/// Every device takes one value for each picture. A value that does not fit the
/// device is an error.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Input {
    /// Hands off. Buttons are up, nothing moves, a knob stays and a gun points away.
    #[default]
    Idle,
    /// Bit `i` is the button that `Device::buttons` lists at `i`.
    Buttons(u32),
    /// Bit `i` is the key that `Device::keys` lists at `i`. The piano has key
    /// number `i + 1` there.
    Keys(u128),
    Gun {
        /// The pixel behind the sight, or none away from the screen.
        aim: Option<(u8, u8)>,
        /// The level of the wire. A Zapper pulses it when the player pulls through,
        /// a Hyper Shot holds it.
        trigger: bool,
        /// The pad in the Hyper Shot.
        buttons: u8,
    },
    /// The 9-bit count that an Arkanoid controller would measure, higher to the right.
    Knob { position: u16, fire: bool },
    /// Steps to the right and down during this picture.
    Motion {
        right: i8,
        down: i8,
        left_button: bool,
        right_button: bool,
    },
    /// Tablet coordinates as the games receive them.
    Stylus {
        x: u8,
        y: u8,
        touch: bool,
        click: bool,
    },
    /// Twenty characters that the Barcode Battler starts to send in this picture.
    Barcode([u8; 20]),
}

impl Input {
    /// A stable form for traces and for `nes-litmus`.
    pub fn words(self) -> [u32; 6] {
        let flag = |b: bool, bit: u32| u32::from(b) << bit;
        let pair = |a: u8, b: u8| u32::from(a) | u32::from(b) << 8;
        let (kind, word) = match self {
            Self::Idle => (0, 0),
            Self::Buttons(held) => (1, held),
            Self::Keys(held) => {
                let part = |i: u32| (held >> (32 * i)) as u32;
                return [2, part(0), part(1), part(2), part(3), 0];
            }
            Self::Gun {
                aim,
                trigger,
                buttons,
            } => {
                let (x, y) = aim.unwrap_or_default();
                let flags = flag(aim.is_some(), 16) | flag(trigger, 17);
                (3, pair(x, y) | flags | u32::from(buttons) << 24)
            }
            Self::Knob { position, fire } => (4, u32::from(position) | flag(fire, 16)),
            Self::Motion {
                right,
                down,
                left_button,
                right_button,
            } => {
                let flags = flag(left_button, 16) | flag(right_button, 17);
                (5, pair(right as u8, down as u8) | flags)
            }
            Self::Stylus { x, y, touch, click } => {
                (6, pair(x, y) | flag(touch, 16) | flag(click, 17))
            }
            Self::Barcode(text) => {
                let mut words = [7; 6];
                for (word, bytes) in words[1..].iter_mut().zip(text.as_chunks::<4>().0) {
                    *word = u32::from_le_bytes(*bytes);
                }
                return words;
            }
        };
        [kind, word, 0, 0, 0, 0]
    }

    /// The opposite of `words`.
    pub fn from_words(words: [u32; 6]) -> Option<Self> {
        let [kind, a, ..] = words;
        let set = |bit: u32| a >> bit & 1 != 0;
        let [low, high, _, top] = a.to_le_bytes();
        Some(match kind {
            0 => Self::Idle,
            1 => Self::Buttons(a),
            2 => Self::Keys((0..4).fold(0, |n, i| n | u128::from(words[i + 1]) << (32 * i))),
            3 => Self::Gun {
                aim: set(16).then_some((low, high)),
                trigger: set(17),
                buttons: top,
            },
            4 => Self::Knob {
                position: a as u16,
                fire: set(16),
            },
            5 => Self::Motion {
                right: low as i8,
                down: high as i8,
                left_button: set(16),
                right_button: set(17),
            },
            6 => Self::Stylus {
                x: low,
                y: high,
                touch: set(16),
                click: set(17),
            },
            7 => {
                let mut text = [0; 20];
                for (bytes, word) in text.as_chunks_mut::<4>().0.iter_mut().zip(&words[1..]) {
                    *bytes = word.to_le_bytes();
                }
                Self::Barcode(text)
            }
            _ => return None,
        })
    }
}
