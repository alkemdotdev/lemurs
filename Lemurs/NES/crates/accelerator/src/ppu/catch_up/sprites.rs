//! Sprite transfers, evaluation, pattern fetches and the eight units over many
//! dots.
use crate::ppu::{
    Ppu,
    sprites::{Units, put_lane},
};

impl Units {
    /// Let the X counters of all units run for `dots` visible dots.
    pub(super) fn count_down(&mut self, dots: u16) {
        if self.counting {
            let x = self.x.to_le_bytes();
            let dots_u8 = u8::try_from(dots).unwrap_or(u8::MAX);
            self.x = u64::from_le_bytes(x.map(|x| x.saturating_sub(dots_u8)));
            // The units stop counting on the dot that finds every counter at zero.
            self.counting = x.into_iter().any(|x| u16::from(x) >= dots);
        }
    }

    /// Dots until each unit shows its first pixel.
    #[inline]
    pub(in crate::ppu) fn waits(&self) -> [u8; 8] {
        if self.counting {
            self.x.to_le_bytes()
        } else {
            [0; 8]
        }
    }

    /// Count down or shift each unit for `dots` visible dots.
    pub(super) fn run(&mut self, dots: u16) {
        if self.lo | self.hi != 0 {
            let waits = self.waits();
            let shift = |plane: u64| {
                let mut planes = plane.to_le_bytes();
                for (plane, wait) in planes.iter_mut().zip(waits) {
                    let gone = u32::from(dots.saturating_sub(u16::from(wait)));
                    *plane = plane.checked_shl(gone).unwrap_or(0);
                }
                u64::from_le_bytes(planes)
            };
            (self.lo, self.hi) = (shift(self.lo), shift(self.hi));
        }
        self.count_down(dots);
    }

    /// Whether the sprite fetches stand where they should after `dot`, from 256
    /// to 320. They read four bytes in the first four of eight dots. Turning
    /// rendering on in the middle of a line breaks that rhythm.
    pub(in crate::ppu) fn in_step(&self, dot: u16) -> bool {
        let (address, increment) = match dot - 256 {
            0 => (0, false),
            dots => {
                let (unit, phase) = ((dots - 1) / 8, (dots - 1) % 8);
                (4 * unit + phase.min(3), phase < 3 || phase == 7)
            }
        };
        !self.full && u16::from(self.addr) == address && self.increment == increment
    }

    /// Whether the unit under the beam holds its own tile after `dot`, or has yet
    /// to read one. If rendering began after that read, the unit fetches the
    /// patterns of an older tile.
    pub(in crate::ppu) fn holds_own_tile(&self, dot: u16) -> bool {
        let dots = usize::from(dot - 256);
        dots % 8 < 2 || self.tile == self.secondary[dots / 8 * 4 + 1]
    }
}

impl Ppu {
    pub(in crate::ppu) fn sprite_height(&self) -> u16 {
        if self.ctrl & 0x20 == 0 { 8 } else { 16 }
    }

    /// Evaluate sprites up to dot `end` of a visible line. The chip spends one
    /// pair of dots on a sprite elsewhere and four on a sprite in range.
    pub(super) fn evaluate_until(&mut self, end: u16) {
        let here = self.dot;
        let mut dot = here;
        if dot < 64 {
            dot = end.min(64);
            self.clear_secondary(dot);
        }
        if dot & 1 != 0 && dot < end {
            dot += 1;
            self.evaluate_dot(dot);
        }
        // Dot 255 rewinds secondary memory, so leave the last pair to the chip.
        let pairs_end = end.min(254) & !1;
        while dot < pairs_end && !self.sprites.done {
            dot += 2 * self.choose_sprites(dot, (pairs_end - dot) / 2);
        }
        if dot < pairs_end {
            // With nothing left to choose, the address still walks on.
            let pairs = (pairs_end - dot) / 2;
            self.oam_addr = self.oam_addr.wrapping_add((4 * pairs) as u8) & 0xfc;
            self.oam_data = self.sprites.secondary[usize::from(self.sprites.used & 31)];
            dot = pairs_end;
        }
        while dot < end {
            dot += 1;
            self.evaluate_dot(dot);
        }
        self.dot = here;
    }

    fn evaluate_dot(&mut self, dot: u16) {
        self.dot = dot;
        self.evaluate_sprites();
    }

    /// The first 64 dots fill secondary memory with $ff.
    fn clear_secondary(&mut self, end: u16) {
        let p = &mut self.sprites;
        if self.dot == 0 {
            p.used = 0;
            p.done = false;
            p.zero_selected = false;
            p.overflow_reads = 0;
        }
        if self.dot < 63 && end >= 63 {
            p.full = false;
        }
        let bytes = (end / 2 - self.dot / 2) as u8;
        if bytes == 32 {
            p.secondary = [0xff; 32];
        } else {
            let first = p.addr;
            for i in 0..bytes {
                p.secondary[usize::from((first + i) & 31)] = 0xff;
            }
        }
        p.addr = if end == 64 { 0 } else { (p.addr + bytes) & 31 };
        self.oam_data = 0xff;
    }

    /// The sprites that evaluation of `line` finds, one bit each. Look only at
    /// those that it can reach from `first` in `pairs` steps.
    #[inline]
    pub(in crate::ppu) fn sprites_in_range(&self, line: u16, first: usize, pairs: usize) -> u64 {
        let line = line as u8;
        let top = line.saturating_sub(self.sprite_height() as u8 - 1);
        let eights = self.oam.as_chunks::<4>().0.as_chunks::<8>().0;
        let reach = first / 8..(first + pairs).min(64).div_ceil(8);
        let mut bits = 0;
        for (i, eight) in eights.iter().enumerate().take(reach.end).skip(reach.start) {
            let found = eight.map(|[y, ..]| u8::from(y.wrapping_sub(top) <= line - top));
            // Gather the lowest bit of each byte, first byte first.
            let found = u64::from_le_bytes(found).wrapping_mul(0x0102_0408_1020_4080) >> 56;
            bits |= found << (8 * i);
        }
        bits
    }

    /// Evaluate sprites for at most `pairs` pairs of dots after dot `dot`.
    /// Return the pairs spent, which is at least one.
    fn choose_sprites(&mut self, dot: u16, pairs: u16) -> u16 {
        let p = &self.sprites;
        let aligned = self.oam_addr & 3 == 0 && p.used & 3 == 0;
        if !aligned || p.used == 32 {
            // This includes the faulty search for a ninth sprite.
            let here = self.dot;
            self.dot = dot + 2;
            self.oam_data = self.oam[usize::from(self.oam_addr)];
            self.evaluate();
            self.dot = here;
            return 1;
        }
        let first = usize::from(self.oam_addr / 4);
        let in_range = self.sprites_in_range(self.scanline, first, pairs.into());
        let p = &mut self.sprites;
        let sprites = self.oam.as_chunks::<4>().0;
        let mut next = u16::from(self.oam_addr / 4);
        let mut left = pairs;
        while left != 0 && next != 64 && p.used != 32 {
            // Skipped sprites leave only the last Y position behind.
            let skipped = (in_range >> next)
                .trailing_zeros()
                .min(64 - u32::from(next));
            let skipped = left.min(skipped as u16);
            let free = usize::from(p.used);
            if skipped != 0 {
                next += skipped;
                left -= skipped;
                p.secondary[free] = sprites[usize::from(next) - 1][0];
                self.oam_data = p.secondary[free];
            } else if left >= 4 {
                p.secondary[free..free + 4].copy_from_slice(&sprites[usize::from(next)]);
                p.zero_selected |= dot == 64 && left == pairs;
                p.used += 4;
                self.oam_data = p.secondary[free + 3];
                next += 1;
                left -= 4;
            } else {
                break;
            }
        }
        if left != pairs {
            p.addr = p.used & 31;
            p.full = p.used == 32;
            p.done = next == 64;
            self.oam_addr = (4 * next) as u8;
            return pairs - left;
        }
        // The span ends in the middle of this sprite.
        let here = self.dot;
        self.dot = dot + 2;
        self.oam_data = self.oam[usize::from(self.oam_addr)];
        self.evaluate();
        self.dot = here;
        1
    }

    /// Fetch the patterns of `count` units in eight dots each. Every latch of
    /// a unit is replaced, so nothing of the current line survives.
    pub(super) fn fetch_units(&mut self, count: u16) {
        let first = (self.dot - 256) / 8;
        let end = first + count;
        if first == 0 {
            self.v = (self.v & 0x7be0) | (self.t & 0x041f);
        }
        // The pre-render line copies the vertical bits on dots 280 to 304.
        if self.scanline == 261 && first < 6 && end >= 3 {
            self.v = (self.v & 0x041f) | (self.t & 0x7be0);
        }
        let height = self.sprite_height();
        let line = self.beam.fetched_line(self.scanline);
        let p = &mut self.sprites;
        let (mut x, mut lo, mut hi, mut flags) = (p.x, p.lo, p.hi, p.flags);
        for unit in first..end {
            let bytes = p.secondary.as_chunks::<4>().0[usize::from(unit & 7)];
            [p.y, p.tile, p.attr, _] = bytes;
            // Dot 261 presents the low plane of the first unit.
            let address = p.pattern_address(line, self.ctrl, 261);
            let mut planes = [0; 2];
            if (line & 255).wrapping_sub(u16::from(p.y)) < height {
                let plane = |address| {
                    let bits = self.board.ppu_read(address);
                    if p.attr & 0x40 == 0 {
                        bits
                    } else {
                        bits.reverse_bits()
                    }
                };
                planes = [plane(address), plane(address | 8)];
            }
            let offset = 8 * unit;
            put_lane(&mut x, offset, bytes[3]);
            put_lane(&mut lo, offset, planes[0]);
            put_lane(&mut hi, offset, planes[1]);
            put_lane(&mut flags, offset, p.flags_of(unit));
            self.fetch_addr = address | 8;
        }
        (p.x, p.lo, p.hi, p.flags) = (x, lo, hi, flags);
        p.addr = (4 * end - 1) as u8;
        p.increment = true;
        self.oam_data = p.secondary[usize::from(p.addr)];
        self.oam_addr = 0;
    }

    /// Dots for which the chip leaves sprite memory alone and every write to
    /// $2004 stores its byte. A transfer that ends by then needs no clock
    /// between its bytes.
    pub(crate) fn dots_sprites_rest(&self) -> u32 {
        if self.dots_before_effect() != u32::MAX || self.uses_sprites() {
            return 0;
        }
        let rendered = if self.rendering() {
            self.dots_to(261, 0) - 1
        } else {
            u32::MAX
        };
        rendered.min(self.dots_to_refresh())
    }

    /// Store up to a page like as many writes to $2004. The last one happens
    /// now, and sprite memory has rested since the first.
    pub(crate) fn load_sprites(&mut self, page: &[u8]) {
        // Writes wrap from the last sprite to the first one.
        let first = usize::from(self.oam_addr);
        let (end, start) = page.split_at(page.len().min(256 - first));
        self.oam[first..first + end.len()].copy_from_slice(end);
        self.oam[..start.len()].copy_from_slice(start);
        for sprite in self.oam.as_chunks_mut::<4>().0 {
            // The third byte has no cells for three of its bits.
            sprite[2] &= 0xe3;
        }
        // Writes advance the address. A whole page brings it back.
        self.oam_addr = self.oam_addr.wrapping_add(page.len() as u8);
        if let Some(&last) = page.last() {
            self.drive(last);
        }
    }
}
