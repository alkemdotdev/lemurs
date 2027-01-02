//! How long the flags in $2002 hold, so that a polling loop need not stop the
//! beam for every read.
use super::LINE;
use crate::ppu::Ppu;

impl Ppu {
    /// Read $2002 when the beam is `ahead` dots further on. Catching up later
    /// then leaves the same state as reading on time. The caller knows from
    /// `dots_to_status_change` that the flags hold that long. It may have asked
    /// some dots ago, when the answer reached further than it would now.
    pub(crate) fn read_status_ahead(&mut self, ahead: u32) -> u8 {
        let now = self.cycles;
        self.cycles += u64::from(ahead);
        let value = self.cpu_read(0x2002);
        self.cycles = now;
        value
    }

    /// Dots until a flag in $2002 may change by itself, never too many. A
    /// wait for sprite zero usually takes two calls: one that reaches the end
    /// of the current sprite fetches, then an exact one from there.
    pub(crate) fn dots_to_status_change(&self) -> u32 {
        if self.hit_pending || self.dots_before_effect() != u32::MAX {
            return 1;
        }
        // Fetches can move the patterns of a line that has yet to come.
        if !self.board.plain_video() {
            return 1;
        }
        let here = (self.scanline, self.dot);
        if here == (241, 0) {
            return 1;
        }
        // A read on the dot before the vertical blank flag would cancel it.
        let blank = self.dots_to(241, 0);
        if self.scanline == 240 {
            return blank;
        }
        if ((241, 1)..(261, 1)).contains(&here) && self.status != 0 {
            return self.dots_to(261, 1);
        }
        if !self.rendering() {
            return blank;
        }
        if (241..261).contains(&self.scanline) {
            return self.dots_to(261, 320);
        }
        if self.dot < 320 {
            // The next line depends on sprites that are still being chosen.
            let fetched = u32::from(320 - self.dot);
            return self
                .dots_to_flag_on_this_line()
                .map_or(fetched, |n| n.min(fetched));
        }
        let (line, start) = if self.scanline == 261 {
            (0, self.dots_to(0, 0))
        } else {
            let line = self.scanline + 1;
            (line, self.dots_to(line.into(), 0))
        };
        if line == 240 {
            return blank;
        }
        let at = |line_ahead: u16, dot: u16| start + u32::from(line_ahead) * LINE + u32::from(dot);
        // An odd pre-render line starts the next picture early.
        let early = self.scanline == 261 && self.ends_short();
        let unit = self
            .pixel_of_unit_zero(0, early)
            .map(|pixel| at(0, pixel + 2));
        if self.oam_addr != 0 {
            // Evaluation starts in the middle of sprite memory. Ask again.
            return unit.map_or(at(0, 65), |n| n.min(at(0, 65)));
        }
        let end = [
            unit,
            self.first_overflow(line..240)
                .map(|(n, dot)| at(n - line, dot)),
        ]
        .into_iter()
        .flatten()
        .min()
        .unwrap_or(blank);
        let collision = self.first_collision(line + 1..240);
        collision.map_or(end, |(n, pixel)| end.min(at(n - line, pixel + 2)))
    }

    /// Dots until the rest of this line may raise a flag.
    fn dots_to_flag_on_this_line(&self) -> Option<u32> {
        if self.scanline >= 240 || self.dot >= 256 {
            return None;
        }
        let early = self.dot == 0 && self.follows_short_picture();
        let pixel = self.pixel_of_unit_zero(self.dot, early);
        let collision = pixel.map(|pixel| pixel + 2 - self.dot);
        [
            collision,
            self.dot_of_earliest_overflow().map(|dot| dot - self.dot),
        ]
        .into_iter()
        .flatten()
        .min()
        .map(u32::from)
    }

    /// The first dot of this line on which the faulty search for a ninth
    /// sprite could succeed, if eight are in reach.
    fn dot_of_earliest_overflow(&self) -> Option<u16> {
        let p = &self.sprites;
        // The first dot starts over.
        let (used, done) = if self.dot == 0 {
            (0, false)
        } else {
            (p.used, p.done)
        };
        if self.status & 0x20 != 0 || done {
            return None;
        }
        if self.oam_addr & 3 == used & 3 {
            // Evaluation compares real Y positions. Count what it can find. A
            // byte read on an odd dot decides about its sprite even if sprite
            // memory or the address has changed since.
            let copying = used & 3 != 0;
            let latched = self.dot > 64 && self.dot & 1 != 0;
            let y = u16::from(self.oam_data);
            let taken = copying || latched && self.scanline.wrapping_sub(y) < self.sprite_height();
            let next = usize::from(self.oam_addr / 4) + usize::from(copying || latched);
            let ahead = self.sprites_in_range(self.scanline, next, 64);
            let ahead = ahead.checked_shr(next as u32).unwrap_or(0).count_ones();
            if u32::from(used / 4) + u32::from(taken) + ahead < 8 {
                return None;
            }
        }
        // A pair of dots for each byte still to copy and one for the search.
        let pairs = u16::from(33 - used);
        Some(if self.dot < 64 {
            64 + 2 * pairs
        } else {
            (self.dot & !1) + 2 * pairs
        })
    }

    /// The first pixel that unit zero could show from pixel `from` of a line,
    /// if it holds sprite zero and a collision is possible there. The first
    /// dot of an early line ignores the sprite counters.
    fn pixel_of_unit_zero(&self, from: u16, early: bool) -> Option<u16> {
        let p = &self.sprites;
        let pattern = (p.lo | p.hi) as u8;
        if p.flags & 0x40 == 0 || pattern == 0 || self.mask & 0x18 != 0x18 {
            return None;
        }
        // Dot 339 starts the counter for the next line.
        let starts = from == 0 && self.dot >= 320 && self.dot < 339;
        let wait = if starts { p.x as u8 } else { p.waits()[0] };
        let pixel = if early {
            from
        } else {
            from + u16::from(wait) + pattern.leading_zeros() as u16
        };
        (pixel < 255 && self.status & 0x40 == 0).then_some(pixel)
    }
}
