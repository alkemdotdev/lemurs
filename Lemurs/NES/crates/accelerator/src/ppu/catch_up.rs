//! Many dots at once while nobody touches a register.
//!
//! `tick` is the reference. After `catch_up` the whole chip equals the same
//! number of ticks, down to latches that no program can read. A register write
//! that lands a few dots late still takes effect at its own dot.
use super::{Ppu, palette_index};
use std::ops::Range;

mod flags;
mod line;
mod lines;
mod paint;
#[cfg(test)]
mod programs;
mod sprites;
mod still;
#[cfg(test)]
mod tests;

pub(super) use lines::SpritesByLine;
pub(super) use paint::Painted;
pub(super) use still::Shown;

/// What the event-driven renderer remembers to save time. It is not part of the chip:
/// two chips in the same state may remember different things.
#[derive(Default)]
pub(super) struct Shortcut<T>(pub(super) T);

/// A copy of the machine forgets it. Finding it again takes less time than
/// carrying it along, and searches and movie players keep many copies.
impl<T: Default> Clone for Shortcut<T> {
    fn clone(&self) -> Self {
        Self(T::default())
    }
}

impl<T> PartialEq for Shortcut<T> {
    fn eq(&self, _: &Self) -> bool {
        true
    }
}

impl<T> Eq for Shortcut<T> {}

#[cfg(test)]
impl<T> std::fmt::Debug for Shortcut<T> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Shortcut")
    }
}

const LINE: u32 = 341;
/// The last dot of a line. An odd picture skips dot 340 of the pre-render line.
/// One blank line can be longer.
const LAST_DOT: u16 = 340;
const PRE_RENDER: u16 = 261;

impl Ppu {
    /// Advance by `dots`. Equal to that many calls of `tick`.
    pub(crate) fn catch_up<const VIDEO: bool>(&mut self, dots: u32) {
        self.advance::<VIDEO>(dots);
        #[cfg(test)]
        crate::bus::shadow::video(self);
    }

    #[inline(never)]
    pub(super) fn advance<const VIDEO: bool>(&mut self, dots: u32) {
        let end = self.cycles + u64::from(dots);
        if !self.board.plain_video() {
            while self.cycles != end {
                self.step::<VIDEO>();
            }
            return;
        }
        let mut mask_landed = false;
        while self.cycles != end {
            let next = self.cycles + 1;
            if self.mask_at == next && self.refill_at != next && !mask_landed {
                mask_landed = self.land_mask();
            }
            if self.refill_at == next || (self.mask_at == next && !mask_landed) {
                self.step::<VIDEO>();
                continue;
            }
            // A mask lands before its dot, and an address after it.
            let before = |at: u64| at.saturating_sub(1);
            let stop = [before(self.mask_at), before(self.refill_at), self.addr_at];
            let stop = stop.into_iter().filter(|&at| at >= next).min();
            let stop = stop.map_or(end, |at| at.min(end));
            self.coast::<VIDEO>((stop - self.cycles) as u32);
            if self.cycles == self.addr_at {
                self.apply_address();
            }
        }
    }

    /// Give pixels of the plane the emphasis of the mask register.
    fn emphasize(&mut self, pixels: Range<usize>) {
        if self.video.tint.is_none() {
            self.video.emphasis[pixels].fill(self.mask >> 5);
        }
    }

    /// Let the mask that is due on the next dot land just before it. Refuse if
    /// that switches rendering on or off in the middle of a line, which only the
    /// dot itself can do.
    fn land_mask(&mut self) -> bool {
        let blank = (240..PRE_RENDER).contains(&self.scanline) && !self.ends_vblank();
        if !blank && self.rendering() != (self.pending_mask & 0x18 != 0) {
            return false;
        }
        self.cycles += 1;
        self.apply_mask();
        self.cycles -= 1;
        true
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
            let last = if self.scanline == PRE_RENDER && self.ends_short() && self.rendering() {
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
        self.scanline == PRE_RENDER - 1 && self.dot == self.last_dot()
    }

    /// Nothing happens from line 240 to line 260 except the flag and the refresh
    /// of sprite memory on PAL.
    fn wait_in_vblank(&mut self, dots: u32) {
        let here = self.place();
        let there = (here + dots).min(self.place_of(PRE_RENDER.into(), 0) - 1);
        let flag = self.place_of(241, 1);
        if here < flag && there >= flag {
            if !self.suppress {
                self.status |= 0x80;
            }
            self.suppress = false;
        }
        self.cycles += u64::from(there - here);
        self.cross_blank(there);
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
                self.emphasize(pixels);
            }
        }
        self.cycles += u64::from(end - self.dot);
        self.dot = end;
    }
}
