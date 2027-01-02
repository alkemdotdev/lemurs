//! The MMC3 interrupt counter. Mirrors `Boards/Parts/A12Counter.lean`.
use crate::region::Ratio;

/// A header selects the usual B/C model. For a known board, the caller
/// can select the revision explicitly without relying on a game database.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Mmc3Chip {
    #[default]
    SharpBC,
    SharpA,
    NecBC,
    NecA,
    /// Acclaim's own chip counts the first of every eight falls of A12.
    McAcc,
    /// The counter inside MMC6, which a header selects. It interrupts at zero like
    /// Sharp B/C and clears like NEC B/C.
    /// <https://forums.nesdev.org/viewtopic.php?p=311338#p311338>
    Mmc6,
}

impl Mmc3Chip {
    /// Whether a clock that leaves the counter at zero interrupts again. The other
    /// chips need a transition to zero.
    pub(crate) fn interrupts_at_zero(self) -> bool {
        matches!(self, Self::SharpBC | Self::McAcc | Self::Mmc6)
    }
}

#[derive(Clone, Default, PartialEq, Eq)]
#[cfg_attr(test, derive(Debug))]
pub(crate) struct A12Counter {
    pub(super) chip: Mmc3Chip,
    pub(crate) latch: u8,
    pub(crate) counter: u8,
    pub(crate) reload: bool,
    reload_blocked: bool,
    pub(crate) enabled: bool,
    pub(crate) pending: bool,
    pub(crate) a12: bool,
    pub(crate) low_since: u64,
    pub(crate) m2_phase: u8,
    /// Falls of A12 in the current group of eight. Only the MC-ACC counts them.
    pub(crate) falls: u8,
    pub(crate) ratio: Ratio,
}

impl A12Counter {
    /// Ports 0 to 3 are $C000, $C001, $E000 and $E001. Port 4 selects the chip.
    pub(super) fn send(&mut self, port: u32, value: u32) {
        match port {
            0 => self.latch = value as u8,
            1 => self.request_reload(),
            2 => (self.enabled, self.pending) = (false, false),
            3 => self.enabled = true,
            4 => {
                self.chip = match value {
                    1 => Mmc3Chip::SharpA,
                    2 => Mmc3Chip::NecBC,
                    3 => Mmc3Chip::NecA,
                    4 => Mmc3Chip::McAcc,
                    5 => Mmc3Chip::Mmc6,
                    _ => Mmc3Chip::SharpBC,
                }
            }
            _ => {}
        }
    }

    pub(crate) fn set_chip(&mut self, chip: Mmc3Chip) {
        self.chip = chip;
    }

    pub(crate) fn chip(&self) -> Mmc3Chip {
        self.chip
    }

    // The counter's physical clear and one-shot reload request are
    // distinct. A manual reload blocks the next request for one clock.
    // https://www.nesdev.org/wiki/MMC3#IRQ_Specifics
    // https://forums.nesdev.org/viewtopic.php?p=310935
    fn request_reload(&mut self) {
        self.counter |= match self.chip {
            Mmc3Chip::SharpBC | Mmc3Chip::SharpA | Mmc3Chip::McAcc => 0x80,
            Mmc3Chip::NecBC | Mmc3Chip::Mmc6 => 0xff,
            Mmc3Chip::NecA => 0xf0,
        };
        self.reload = !self.reload_blocked;
        self.falls = 0;
    }

    /// A rising edge counts after three falling M2 edges with A12 low.
    /// Count edges in (low_since, dot], not a fixed number of PPU dots. The
    /// MC-ACC has no such filter and counts the first of every eight falls.
    #[inline]
    pub(crate) fn observe(&mut self, addr: u16, dot: u64) {
        let high = addr & 0x1000 != 0;
        if self.a12 == high {
            return;
        }
        self.a12 = high;
        if self.chip == Mmc3Chip::McAcc {
            self.count_fall(!high);
        } else if high && self.low_for_three_edges(dot) {
            self.clock();
        }
        if !high {
            self.low_since = dot;
        }
    }

    #[cold]
    fn count_fall(&mut self, falls: bool) {
        if falls {
            let first = self.falls == 0;
            self.falls = (self.falls + 1) & 7;
            if first {
                self.clock();
            }
        }
    }

    /// Three M2 edges span from 7 dots to 10 dots on every console, and the phase
    /// takes up to 2 dots more off a time near power-on. A pattern fetch leaves A12
    /// low for 4 dots or at least 12 dots, which needs no division.
    #[inline]
    fn low_for_three_edges(&self, dot: u64) -> bool {
        match dot.saturating_sub(self.low_since) {
            0..7 => false,
            12.. => true,
            _ => {
                let since = |t: u64| t.saturating_sub(u64::from(self.m2_phase));
                self.ratio.edges(since(self.low_since), since(dot)) >= 3
            }
        }
    }

    /// One edge that counts.
    #[inline]
    pub(crate) fn clock(&mut self) {
        let old = self.counter;
        self.counter = if old == 0 || self.reload {
            self.latch
        } else {
            old - 1
        };
        // An MC-ACC interrupted 241 times in a picture whose handler wrote $C001
        // each time, so nothing blocks its next reload.
        // https://forums.nesdev.org/viewtopic.php?p=128148
        self.reload_blocked = self.reload && self.chip != Mmc3Chip::McAcc;
        self.reload = false;
        // Masking IRQ leaves the counter running.
        if self.counter == 0 && self.enabled {
            self.pending |= old != 0 || self.chip.interrupts_at_zero();
        }
    }
}

// The board and the caller decide the chip, the region decides the ratio.
crate::state::state!(A12Counter {
    latch, counter, reload, reload_blocked, enabled, pending, a12, low_since, m2_phase, falls;
    chip, ratio,
});
