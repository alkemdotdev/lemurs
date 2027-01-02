//! Repeated register accesses in one step.
use super::{DECAY_DOTS, Ppu};

impl Ppu {
    /// Whether this write changes nothing but the last byte on the bus. Many
    /// programs repeat the value that $2000 already holds.
    pub(crate) fn only_drives_bus(&self, addr: u16, value: u8) -> bool {
        addr & 7 == 0
            && !self.warming
            && self.ctrl == value
            && self.t & 0x0c00 == u16::from(value & 3) << 10
    }

    /// Do such a write when the beam is `ahead` dots further on.
    pub(crate) fn drive_ahead(&mut self, value: u8, ahead: u32) {
        self.cycles += u64::from(ahead);
        self.drive(value);
        self.cycles -= u64::from(ahead);
    }

    /// Whether writing this to $2000 turns the NMI output on or off.
    pub(crate) fn toggles_nmi(&self, value: u8) -> bool {
        (self.ctrl ^ value) & 0x80 != 0
    }

    /// The dot on which $2002 can first answer differently from the read that
    /// came last, if no flag changes before dot `flags`. The bits below the
    /// flags repeat the last byte on the bus until its charge decays.
    pub(crate) fn change_of_status_byte(&self, flags: u64) -> u64 {
        if (self.latch ^ self.status) & 0xe0 != 0 {
            // That read cleared the vertical blank flag, or it missed a flag that
            // rose on its last dot.
            return 0;
        }
        let decay = self.low_at + DECAY_DOTS;
        if self.latch & 0x1f == 0 || decay <= self.cycles {
            flags
        } else {
            flags.min(decay)
        }
    }

    /// Repeat the last read of $2002 this many dots after it. It gives the same
    /// answer and only recharges the bus.
    pub(crate) fn repeat_status_read(&mut self, dots: u32) {
        self.bit5_at += u64::from(dots);
        self.high_at += u64::from(dots);
    }

    /// Write each byte to $2004, six dots apart, and finish one dot after the
    /// last write. Sprite memory has to rest until then.
    pub(crate) fn copy_sprites<const VIDEO: bool>(&mut self, bytes: &[u8]) {
        self.advance::<VIDEO>(6 * bytes.len() as u32 - 1);
        self.load_sprites(bytes);
        self.catch_up::<VIDEO>(1);
    }
}
