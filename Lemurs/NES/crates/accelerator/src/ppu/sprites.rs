//! Secondary OAM, pattern fetches and the eight byte-wide sprite lanes of PPUSprites.lean.
use super::Ppu;

#[cfg_attr(test, derive(Debug))]
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Units {
    pub(super) secondary: [u8; 32],
    pub(super) used: u8,
    pub(super) done: bool,
    pub(super) overflow_reads: u8,
    pub(super) zero_selected: bool,
    pub(super) addr: u8,
    pub(super) full: bool,
    pub(super) increment: bool,
    pub(super) y: u8,
    pub(super) tile: u8,
    pub(super) attr: u8,
    pub(super) x: u64,
    pub(super) counting: bool,
    pub(super) lo: u64,
    pub(super) hi: u64,
    pub(super) flags: u64,
}

const HIGH: u64 = 0x8080_8080_8080_8080;

#[inline]
pub(super) fn put_lane(word: &mut u64, offset: u16, value: u8) {
    *word = (*word & !(0xff << offset)) | (u64::from(value) << offset);
}

#[inline]
fn shift_plane(plane: u64, hold: u64) -> u64 {
    (plane & hold) | ((plane << 1) & 0xfefe_fefe_fefe_fefe & !hold)
}

impl Units {
    pub(super) fn new() -> Self {
        Self {
            secondary: [0xff; 32],
            used: 0,
            done: false,
            overflow_reads: 0,
            zero_selected: false,
            addr: 0,
            full: false,
            increment: false,
            y: 0xff,
            tile: 0xff,
            attr: 0xff,
            x: 0,
            counting: false,
            lo: 0,
            hi: 0,
            flags: 0,
        }
    }

    #[inline]
    pub(super) fn step_secondary(&mut self) {
        if self.increment {
            if !self.full {
                self.full = self.addr == 31;
                self.addr = (self.addr + 1) & 31;
            }
            self.increment = false;
        }
    }

    #[inline]
    fn counters(&self) -> u64 {
        if self.counting {
            (((self.x & !HIGH) + !HIGH) | self.x) & HIGH
        } else {
            0
        }
    }

    #[inline]
    pub(super) fn blank(&mut self) {
        if self.counting {
            let active = self.counters();
            self.x -= active >> 7;
            self.counting = active != 0;
        }
    }

    /// Read before shifting, sharing the lane mask between both operations.
    #[inline]
    pub(super) fn pixel_and_shift(&mut self, early: bool, enabled: bool) -> u8 {
        let active = self.counters();
        let waiting = if early { 0 } else { active };
        let shown = (self.lo | self.hi) & HIGH & !waiting;
        let pixel = if enabled && shown != 0 {
            let offset = shown.trailing_zeros() & 56;
            let first = shown.isolate_lowest_one();
            ((self.flags >> offset) as u8)
                | u8::from(self.lo & first != 0)
                | (u8::from(self.hi & first != 0) << 1)
        } else {
            0
        };
        let hold = (waiting >> 7) * 255;
        self.lo = shift_plane(self.lo, hold);
        self.hi = shift_plane(self.hi, hold);
        self.x -= active >> 7;
        self.counting = active != 0;
        pixel
    }

    /// The palette, priority and sprite-zero bits that `unit` keeps.
    #[inline]
    pub(super) fn flags_of(&self, unit: u16) -> u8 {
        let zero = if unit == 0 && self.zero_selected {
            0x40
        } else {
            0
        };
        zero | 0x10 | (self.attr & 0x20) | ((self.attr & 3) << 2)
    }

    fn latch(&mut self, phase: u16, offset: u16, data: u8) {
        match phase {
            0 => self.y = data,
            1 => self.tile = data,
            2 => {
                self.attr = data;
                let flags = self.flags_of(offset / 8);
                put_lane(&mut self.flags, offset, flags);
            }
            3 => put_lane(&mut self.x, offset, data),
            _ => {}
        }
    }

    pub(super) fn pattern_address(&self, line: u16, ctrl: u8, dot: u16) -> u16 {
        let tile = u16::from(self.tile);
        let mut row = line.wrapping_sub(u16::from(self.y)) & 15;
        if self.attr & 0x80 != 0 {
            row ^= 15;
        }
        let fine = (row & 7) | ((dot & 2) << 2);
        if ctrl & 0x20 != 0 {
            ((tile & 1) << 12) | ((tile & 0xfe) << 4) | ((row & 8) << 1) | fine
        } else {
            (u16::from(ctrl & 8) << 9) | (tile << 4) | fine
        }
    }
}

impl Ppu {
    pub(super) fn evaluate(&mut self) {
        let p = &mut self.sprites;
        let addr = self.oam_addr;
        let next = addr.wrapping_add(4);
        let height = if self.ctrl & 0x20 == 0 { 8 } else { 16 };
        let in_range = self.scanline.wrapping_sub(u16::from(self.oam_data)) < height;
        if p.done {
            self.oam_addr = next & 0xfc;
            self.oam_data = p.secondary[usize::from(p.used & 31)];
        } else if p.used < 32 {
            p.secondary[usize::from(p.used)] = self.oam_data;
            let copy = p.used & 3 != 0 || in_range;
            self.oam_addr = if !copy {
                next & 0xfc
            } else if p.used & 3 == 3 && !in_range {
                addr.wrapping_add(1) & 0xfc
            } else {
                addr.wrapping_add(1)
            };
            p.done = if copy { addr == 255 } else { next < addr };
            p.used += u8::from(copy);
            p.addr = p.used & 31;
            p.full = p.used == 32;
            p.zero_selected |= self.dot == 66 && copy;
        } else {
            self.oam_data = p.secondary[0];
            if p.overflow_reads != 0 || in_range {
                p.overflow_reads = if p.overflow_reads == 0 {
                    3
                } else {
                    p.overflow_reads - 1
                };
                self.status |= 0x20;
                p.done = p.overflow_reads == 0;
                self.oam_addr = addr.wrapping_add(1) & if p.done { 0xfc } else { 0xff };
            } else {
                // Diagonal increment, no carry from byte to sprite number.
                self.oam_addr = (next & 0xfc) | (addr.wrapping_add(1) & 3);
                p.done = next < addr;
            }
        }
    }

    #[inline]
    pub(super) fn evaluate_sprites(&mut self) {
        let p = &mut self.sprites;
        if self.dot == 255 {
            p.addr = 0;
            p.full = false;
        }
        if self.scanline == 261 {
            if self.dot == 1 {
                let src = usize::from(self.oam_addr >> 3);
                let dst = usize::from(self.frozen_oam_row);
                if src != dst && self.beam.corrupts_sprites {
                    self.oam.copy_within(src * 8..src * 8 + 8, dst * 8);
                    p.secondary[dst] = p.secondary[src];
                }
                self.frozen_oam_row = 0;
            }
        } else if self.dot <= 64 {
            if self.dot == 1 {
                p.used = 0;
                p.done = false;
                p.zero_selected = false;
                p.overflow_reads = 0;
            }
            if self.dot == 63 {
                p.full = false;
            }
            if self.dot & 1 == 0 {
                p.secondary[usize::from(p.addr)] = 0xff;
                p.addr = if self.dot == 64 { 0 } else { (p.addr + 1) & 31 };
            }
            self.oam_data = 0xff;
        } else if self.dot & 1 != 0 {
            self.oam_data = self.oam[usize::from(self.oam_addr)];
        } else {
            self.evaluate();
        }
    }

    pub(super) fn fetch_sprite(&mut self, was_rendering: bool) {
        let phase = (self.dot - 1) & 7;
        let offset = (self.dot - 257) & 56;
        let p = &mut self.sprites;
        p.step_secondary();
        self.oam_data = p.secondary[usize::from(p.addr)];
        p.latch(phase, offset, self.oam_data);
        p.increment = phase < 3 || phase == 7;
        let old_v = self.v;
        if self.dot == 257 {
            self.v = (self.v & 0x7be0) | (self.t & 0x041f);
        }
        self.oam_addr = 0;
        if phase & 1 == 0 {
            let addr = if phase < 4 {
                0x2000 | (self.v & 0xf00) | (old_v & 255)
            } else {
                let line = self.beam.fetched_line(self.scanline);
                p.pattern_address(line, self.ctrl, self.dot)
            };
            self.present_fetch(addr);
        } else if phase < 4 {
            // The PPU reads the name table twice here and drops both bytes.
            if was_rendering && self.board.watches_fetches() {
                self.fetch(self.fetch_addr);
            }
        } else if was_rendering {
            let height = if self.ctrl & 0x20 == 0 { 8 } else { 16 };
            let line = self.beam.fetched_line(self.scanline) & 255;
            let in_range = line.wrapping_sub(u16::from(p.y)) < height;
            let reflect = p.attr & 0x40 != 0;
            // Even an empty slot reads pattern bytes and can switch an MMC2 bank.
            let bits = if in_range || self.board.watches_fetches() {
                self.fetch(self.fetch_addr)
            } else {
                0
            };
            let bits = if in_range { bits } else { 0 };
            let bits = if reflect { bits.reverse_bits() } else { bits };
            let plane = if phase == 5 {
                &mut self.sprites.lo
            } else {
                &mut self.sprites.hi
            };
            put_lane(plane, offset, bits);
        }
    }

    #[inline]
    pub(super) fn sprite_idle(&mut self) {
        let p = &mut self.sprites;
        if self.dot == 321 {
            p.step_secondary();
        } else if self.dot == 339 {
            p.addr = 0;
            p.full = false;
            p.counting = true;
        }
        self.oam_data = p.secondary[usize::from(p.addr)];
    }
}

crate::state::state!(Units {
    secondary,
    used,
    done,
    overflow_reads,
    zero_selected,
    addr,
    full,
    increment,
    y,
    tile,
    attr,
    x,
    counting,
    lo,
    hi,
    flags,
});
