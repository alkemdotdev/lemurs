//! Keyboards. Mirrors `Ports/Keyboard.lean`.

/// The circuit of the Family BASIC and Subor keyboards.
#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(super) struct Keyboard {
    pub(super) held: u128,
    row: u8,
}

impl Keyboard {
    pub(super) const KEYS: u32 = 72;

    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if new & 1 != 0 {
            self.row = 0;
        } else if old & 3 == 2 && new & 2 == 0 {
            // The tenth row has no keys.
            self.row = (self.row + 1) % 10;
        }
    }

    /// A held key reads 0.
    pub(super) fn lines(&self, port: usize, pins: u8) -> u8 {
        if port == 0 || pins & 4 == 0 {
            return 0;
        }
        let keys = self.held >> (8 * self.row + 2 * (pins & 2));
        (!keys as u8 & 15) << 1
    }
}

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(super) struct Piano {
    pub(super) held: u128,
    row: u8,
    second: bool,
}

impl Piano {
    pub(super) const KEYS: u32 = 36;

    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if new & 2 != 0 {
            (self.row, self.second) = (0, false);
        } else if old & 1 != 0 && new & 1 == 0 {
            (self.row, self.second) = ((self.row + 1).min(7), false);
        }
    }

    pub(super) fn clock(&mut self, port: usize) {
        self.second ^= port == 1;
    }

    /// Row 0 has keys 1 and 2. Every other row has four keys and then two.
    pub(super) fn lines(&self, port: usize) -> u8 {
        match (port, self.second, self.row) {
            (0, ..) | (_, false, 0) => 0,
            (_, true, row) => ((self.held >> (6 * row)) as u8 & 3) << 1,
            (_, false, row) => ((self.held >> (6 * row - 4)) as u8 & 15) << 1,
        }
    }
}

crate::state::state!(Keyboard { held, row });
crate::state::state!(Piano { held, row, second });
