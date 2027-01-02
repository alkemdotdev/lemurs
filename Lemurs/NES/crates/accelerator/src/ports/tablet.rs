//! The Oeka Kids tablet. Mirrors `Ports/Tablet.lean`.

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, Default, PartialEq, Eq)]
pub(super) struct Tablet {
    pub(super) at: [u8; 2],
    pub(super) touch: bool,
    pub(super) click: bool,
    /// X, Y, touch and click from bit 17 to bit 0.
    report: u32,
    /// Bits taken since the strobe.
    taken: u8,
}

impl Tablet {
    pub(super) fn drive(&mut self, old: u8, new: u8) {
        if new & 1 == 0 {
            return;
        }
        if old & 1 == 0 {
            let [x, y] = self.at.map(u32::from);
            self.report = x << 10 | y << 2 | u32::from(self.touch) << 1 | u32::from(self.click);
            self.taken = 0;
        }
        if old & 2 == 0 && new & 2 != 0 {
            self.taken = self.taken.saturating_add(1);
        }
    }

    /// D3 is the inverted bit.
    pub(super) fn lines(&self, port: usize, pins: u8) -> u8 {
        if port == 0 || pins & 1 == 0 {
            return 0;
        }
        let position = self.taken.max(1);
        let bit = position <= 18 && self.report >> (18 - position) & 1 != 0;
        u8::from(pins & 2 == 0) << 2 | u8::from(!bit) << 3
    }
}

crate::state::state!(Tablet {
    at,
    touch,
    click,
    report,
    taken
});
