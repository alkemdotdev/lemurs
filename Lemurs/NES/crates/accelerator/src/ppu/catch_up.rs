//! Many dots at once while nobody touches a register.
//!
//! `tick` is the reference. After `catch_up` the whole chip equals the same
//! number of ticks, down to latches that no program can read. A register write
//! that lands a few dots late still goes through `tick` at its own dot.
use super::{Ppu, palette_index};

mod flags;
mod line;
mod lines;
mod paint;
#[cfg(test)]
mod programs;
mod sprites;
#[cfg(test)]
mod tests;

pub(super) use lines::SpritesByLine;

const LINE: u32 = 341;
/// The last dot of a line. An odd picture skips dot 340 of the pre-render line.
const LAST_DOT: u16 = 340;
const VBLANK_FLAG: u32 = 241 * LINE + 1;
const PRE_RENDER: u16 = 261;

impl Ppu {
    /// Advance by `dots`. Equal to that many calls of `tick`.
    pub(crate) fn catch_up<const VIDEO: bool>(&mut self, dots: u32) {
        self.advance::<VIDEO>(dots);
        #[cfg(test)]
        crate::bus::shadow::video(self);
    }

    #[inline(never)]
    pub(super) fn advance<const VIDEO: bool>(&mut self, mut dots: u32) {
        while dots != 0 {
            let quiet = self.dots_before_effect().min(dots);
            if quiet == 0 {
                self.step::<VIDEO>();
                dots -= 1;
            } else {
                self.coast::<VIDEO>(quiet);
                dots -= quiet;
            }
        }
    }

    #[inline(never)]
    fn step<const VIDEO: bool>(&mut self) {
        self.tick::<VIDEO>();
    }

    /// Dots before a delayed $2001, $2006 or $2007 access takes effect.
    #[inline]
    pub(super) fn dots_before_effect(&self) -> u32 {
        let now = self.cycles;
        let pending = [self.mask_at, self.addr_at, self.refill_at];
        if pending.iter().all(|&at| at <= now) {
            return u32::MAX;
        }
        let next = pending.into_iter().filter(|&at| at > now).min();
        next.map_or(u32::MAX, |at| (at - now - 1) as u32)
    }

    /// Advance while no delayed access takes effect.
    fn coast<const VIDEO: bool>(&mut self, dots: u32) {
        let target = self.cycles + u64::from(dots);
        // Whether the beam crossed all of this line under the current registers.
        // The next one then depends on memory alone.
        let mut settled = false;
        // Whole lines need a few tables first, more of them to draw.
        let worthwhile = if VIDEO { 5 } else { 2 };
        while self.cycles != target {
            let left = (target - self.cycles) as u32;
            let last = if self.scanline == PRE_RENDER && self.odd && self.rendering() {
                LAST_DOT - 1
            } else {
                LAST_DOT
            };
            let lines = (left / LINE).min(239u32.saturating_sub(self.scanline.into()));
            if (240..PRE_RENDER).contains(&self.scanline) && !self.ends_vblank() {
                self.wait_in_vblank(left);
            } else if self.dot < last {
                let end = (u32::from(self.dot) + left).min(last.into()) as u16;
                if self.rendering() {
                    let rewound = self.oam_addr == 0 && self.sprites.addr == 0;
                    settled = self.dot == 0 && rewound && end == LAST_DOT;
                    self.render_until::<VIDEO>(end);
                } else {
                    self.hide_until::<VIDEO>(end);
                }
            } else if settled && lines >= worthwhile {
                self.render_lines::<VIDEO>(lines as u16);
            } else {
                // Rendering can also begin on the dot that an odd picture skips.
                self.step::<VIDEO>();
            }
        }
    }

    /// The next dot belongs to the pre-render line.
    fn ends_vblank(&self) -> bool {
        self.scanline == PRE_RENDER - 1 && self.dot == LAST_DOT
    }

    /// Nothing happens from line 240 to line 260 except the flag.
    fn wait_in_vblank(&mut self, dots: u32) {
        let here = u32::from(self.scanline) * LINE + u32::from(self.dot);
        let there = (here + dots).min(u32::from(PRE_RENDER) * LINE - 1);
        if here < VBLANK_FLAG && there >= VBLANK_FLAG {
            if !self.suppress {
                self.status |= 0x80;
            }
            self.suppress = false;
        }
        self.cycles += u64::from(there - here);
        self.scanline = (there / LINE) as u16;
        self.dot = (there % LINE) as u16;
    }

    /// Advance to dot `end` of a line with rendering off. The beam shows one
    /// color and the sprite units go on counting.
    fn hide_until<const VIDEO: bool>(&mut self, end: u16) {
        if self.scanline == PRE_RENDER && self.dot == 0 {
            self.status = 0;
            self.warming = false;
        }
        self.sprites.step_secondary();
        let (first, last) = (self.dot, end.min(256));
        if self.scanline < 240 && first < last {
            self.sprites.count_down(last - first);
            let row = self.scanline.wrapping_sub(self.video.first);
            if VIDEO && row < self.video.height {
                let start = usize::from(row) * 256;
                let pixels = start + usize::from(first)..start + usize::from(last);
                // The scroll position can point into the palette.
                let index = if self.v & 0x3f00 == 0x3f00 {
                    palette_index(self.v)
                } else {
                    0
                };
                let shown = if self.mask & 1 == 0 { 0x3f } else { 0x30 };
                self.video.pixels[pixels.clone()].fill(self.palette[index] & shown);
                self.video.emphasis[pixels].fill(self.mask >> 5);
            }
        }
        self.cycles += u64::from(end - self.dot);
        self.dot = end;
    }
}
