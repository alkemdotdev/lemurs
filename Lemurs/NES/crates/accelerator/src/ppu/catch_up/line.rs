//! Parts of one rendered line, eight dots at a time.
//!
//! The chip repeats itself every eight dots. It shifts one tile out of the
//! background registers and fetches another tile or the patterns of one sprite.
use super::paint::{Background, COLOR, Row, Strip, leading, spread};
use crate::{
    board::PatternTables,
    ppu::{Ppu, inc_x, inc_y},
};

/// Below this many dots single steps are faster.
const WORTHWHILE: u16 = 4;

impl Ppu {
    /// Advance to dot `end` of the current line, which is being rendered.
    pub(super) fn render_until<const VIDEO: bool>(&mut self, end: u16) {
        if self.dot < 256 {
            self.cross_pixels::<VIDEO>(end.min(256));
        }
        if self.dot < end && self.dot < 320 {
            self.cross_sprite_fetches(end.min(320));
        }
        if self.dot < end && self.dot < 336 {
            self.cross_tile_fetches::<VIDEO>(end.min(336));
        }
        if self.dot < end {
            if (self.dot, end) == (336, 340) {
                self.finish_line();
            } else {
                self.render_dots::<VIDEO>(end);
            }
        }
    }

    /// Render dot by dot. No delayed access takes effect on the way.
    #[inline(never)]
    fn render_dots<const VIDEO: bool>(&mut self, end: u16) {
        while self.dot < end {
            self.cycles += 1;
            self.dot += 1;
            if (self.scanline, self.dot) == (261, 1) {
                self.status = 0;
                self.warming = false;
            }
            self.render_tick::<VIDEO>(true);
        }
    }

    /// Dots 1 to 256 show the background and the sprites and fetch 32 tiles.
    fn cross_pixels<const VIDEO: bool>(&mut self, end: u16) {
        if self.starts_early() {
            self.render_dots::<VIDEO>(1);
        }
        if end - self.dot < WORTHWHILE {
            self.render_dots::<VIDEO>(end);
            return;
        }
        let row = self.scanline.wrapping_sub(self.video.first);
        let shown = VIDEO && row < self.video.height;
        let drawn = self.scanline < 240 && (shown || self.zero_matters(end));
        if self.scanline < 240 {
            self.raise_pending_hit();
            self.evaluate_until(end);
            if !drawn {
                self.sprites.run(end - self.dot);
            }
        } else {
            self.cross_pre_render(end);
        }
        // Finish a tile that is under the beam before anything else.
        let tile_end = if self.dot & 7 == 0 {
            self.dot
        } else {
            end.min((self.dot | 7) + 1)
        };
        for end in [tile_end, end] {
            let dots = end - self.dot;
            if dots == 0 {
                continue;
            }
            if drawn {
                self.raise_pending_hit();
                self.draw(dots.into(), shown);
                self.sprites.run(dots);
            }
            self.fetch_background(dots);
            self.pass(dots);
        }
    }

    /// What dots 1 to 256 of the pre-render line do besides fetching tiles.
    fn cross_pre_render(&mut self, end: u16) {
        if self.dot == 0 {
            self.status = 0;
            self.warming = false;
            self.refresh_oam();
        }
        if self.dot < 255 && end >= 255 {
            self.sprites.addr = 0;
            self.sprites.full = false;
        }
    }

    /// Dots 257 to 320 fetch the patterns of eight sprites.
    fn cross_sprite_fetches(&mut self, end: u16) {
        // Finish a unit that is under the beam before anything else.
        self.fetch_sprite_dots(end.min(self.dot.next_multiple_of(8)));
        let units = (end - self.dot) / 8;
        if units != 0 && self.sprites.in_step(self.dot) {
            self.fetch_units(units);
            self.pass(8 * units);
        }
        self.fetch_sprite_dots(end);
    }

    #[inline(never)]
    fn fetch_sprite_dots(&mut self, end: u16) {
        while self.dot < end {
            self.cycles += 1;
            self.dot += 1;
            if self.scanline == 261 && (280..=304).contains(&self.dot) {
                self.v = (self.v & 0x041f) | (self.t & 0x7be0);
            }
            self.fetch_sprite(true);
        }
    }

    /// Dots 321 to 336 fetch the first two tiles of the next line.
    fn cross_tile_fetches<const VIDEO: bool>(&mut self, end: u16) {
        self.render_dots::<VIDEO>(end.min(self.dot.next_multiple_of(8)));
        let tiles = (end - self.dot) / 8;
        if tiles != 0 {
            self.prefetch_tiles(tiles);
        }
        self.render_dots::<VIDEO>(end);
    }

    /// The first dot after a short picture ignores the sprite counters.
    fn starts_early(&self) -> bool {
        self.scanline == 0 && self.dot == 0 && !self.odd && self.sprites.lo | self.sprites.hi != 0
    }

    /// Let the beam cross `dots` more dots of this line and show the board
    /// every address that was on the bus.
    pub(super) fn pass(&mut self, dots: u16) {
        if self.board.clocks_irq() {
            let tables = self.pattern_tables(self.unit_tables());
            let start = self.cycles - u64::from(self.dot);
            self.board
                .present(tables, self.dot + 1, self.dot + dots, start);
        }
        self.cycles += u64::from(dots);
        self.dot += dots;
    }

    pub(in crate::ppu) fn pattern_tables(&self, units: u8) -> PatternTables {
        PatternTables::new(self.ctrl & 16 != 0, units)
    }

    /// The pattern table that each of the eight units reads. A tall sprite
    /// chooses its own. An empty slot holds tile $ff.
    pub(in crate::ppu) fn unit_tables(&self) -> u8 {
        if self.ctrl & 0x20 == 0 {
            return if self.ctrl & 8 == 0 { 0 } else { 0xff };
        }
        let units = self.sprites.secondary.as_chunks::<4>().0;
        units
            .iter()
            .rev()
            .fold(0, |bits, unit| bits << 1 | unit[1] & 1)
    }

    pub(super) fn raise_pending_hit(&mut self) {
        if self.hit_pending {
            self.status |= 0x40;
            self.hit_pending = false;
        }
    }

    /// Dot 1 of the pre-render line copies eight bytes of sprite memory when
    /// rendering stopped in the middle of clearing secondary memory.
    fn refresh_oam(&mut self) {
        self.dot = 1;
        self.evaluate_sprites();
        self.dot = 0;
    }

    /// Whether sprite zero can change any state before or on dot `end`.
    fn zero_matters(&self, end: u16) -> bool {
        let p = &self.sprites;
        p.flags & 0x40 != 0
            && (p.lo | p.hi) & 0xff != 0
            && self.mask & 0x18 == 0x18
            && u16::from(p.waits()[0]) < end - self.dot
            && (self.status & 0x40 == 0 || end != 256)
    }

    /// Draw the next `dots` pixels from the shift registers, the tiles behind
    /// them and the sprite units. Report collisions. Change nothing else.
    fn draw(&mut self, dots: usize, shown: bool) {
        let first = usize::from(self.dot);
        let backdrop = self.backdrop();
        let mut row: Row = [backdrop; 34];
        let mut scroll = 0;
        if self.mask & 8 != 0 {
            let colors = self.background_colors();
            let background = Background::new(&self.board, self.ctrl & 16 != 0, &colors);
            // The next pixel leaves at the top of the shift registers.
            let [lo, hi, attr_lo, attr_hi] =
                [self.bg_lo, self.bg_hi, self.attr_lo, self.attr_hi].map(u16::to_be_bytes);
            for i in 0..2 {
                row[i] = background.shifted([lo[i], hi[i]], [attr_lo[i], attr_hi[i]]);
            }
            let end = (dots + 6) / 8 + 1;
            background.paint_line(self.v, 2..end, &mut row);
            scroll = usize::from(self.fine_x);
        }
        let pixels: &mut [u8; 264] = row.as_flattened_mut()[scroll..scroll + 264]
            .as_mut_array()
            .expect("one line and eight pixels");
        if first < 8 && self.mask & 2 == 0 {
            pixels[..8 - first].fill(backdrop[0]);
        }
        if self.mask & 16 != 0 && self.sprites.lo | self.sprites.hi != 0 {
            self.cover_with_units(pixels, dots);
        }
        if shown {
            let start = usize::from(self.scanline - self.video.first) * 256 + first;
            let out = &mut self.video.pixels[start..start + dots];
            for (out, pixel) in out.iter_mut().zip(&*pixels) {
                *out = pixel & COLOR;
            }
            self.video.emphasis[start..start + dots].fill(self.mask >> 5);
        }
    }

    /// Lay the eight units over the next `dots` pixels, first unit in front.
    fn cover_with_units(&mut self, pixels: &mut [u8; 264], dots: usize) {
        let first = usize::from(self.dot);
        let waits = self.sprites.waits();
        let [lo, hi, flags] =
            [self.sprites.lo, self.sprites.hi, self.sprites.flags].map(u64::to_le_bytes);
        for unit in 0..8 {
            let wait = usize::from(waits[unit]);
            if lo[unit] | hi[unit] == 0 || wait >= dots {
                continue;
            }
            let strip = Strip {
                lo: spread(lo[unit]),
                hi: spread(hi[unit]),
                behind: flags[unit] & 0x20 != 0,
                colors: self.sprite_colors(flags[unit] >> 2 & 7),
            };
            let met = strip.cover(pixels, wait, self.sprite_window(first + wait));
            if flags[unit] & 0x40 != 0 {
                self.collide(met & leading(255 - first - wait), dots - wait);
            }
        }
    }

    /// Of eight sprite pixels starting at `x`, those that the left column shows.
    #[inline(always)]
    pub(super) fn sprite_window(&self, x: usize) -> u64 {
        if x < 8 && self.mask & 4 == 0 {
            !leading(8 - x)
        } else {
            u64::MAX
        }
    }

    /// The status register reports a collision one dot later. `seen` pixels of
    /// the sprite have passed the beam.
    fn collide(&mut self, met: u64, seen: usize) {
        if met & leading(seen - 1) != 0 {
            self.status |= 0x40;
        }
        self.hit_pending = met & leading(seen) & !leading(seen - 1) != 0;
    }

    /// Fetch the background for `dots` dots, up to dot 256 at most. Start
    /// between two tiles or stay within one.
    fn fetch_background(&mut self, dots: u16) {
        if self.dot & 7 == 0 {
            self.fetch_tiles(dots / 8);
            self.fetch_part(0, dots & 7);
        } else {
            self.fetch_part(self.dot & 7, dots);
        }
        if self.dot + dots == 256 {
            self.v = inc_y(self.v);
        }
    }

    /// Fetch whole background tiles. The shift registers hold only two, so
    /// earlier ones move the scroll position and leave nothing else behind.
    fn fetch_tiles(&mut self, count: u16) {
        let lost = count.saturating_sub(2);
        let column = (self.v & 31) + lost;
        self.v = ((self.v & !31) | (column & 31)) ^ ((column & 32) << 5);
        for _ in lost..count {
            self.tile = self.read(self.background_addr(1));
            self.tile_attr = (self.read(self.background_addr(3)) >> self.quadrant()) & 3;
            self.pattern = self.read(self.background_addr(5));
            self.fetch_addr = self.background_addr(7);
            self.shift_in_tile(self.read(self.fetch_addr), 8);
        }
    }

    /// The next `dots` dots of one tile's fetch, after `done` of its eight.
    fn fetch_part(&mut self, done: u16, dots: u16) {
        for phase in done + 1..=done + dots {
            if phase & 1 != 0 {
                self.fetch_addr = self.background_addr(phase);
                continue;
            }
            let data = self.read(self.fetch_addr);
            match phase {
                2 => self.tile = data,
                4 => self.tile_attr = (data >> self.quadrant()) & 3,
                6 => self.pattern = data,
                _ => {
                    self.shift_in_tile(data, dots);
                    return;
                }
            }
        }
        // The high plane shifts ones in until the next tile replaces them.
        self.bg_lo <<= dots;
        self.bg_hi = (self.bg_hi << dots) | ((1 << dots) - 1);
        self.attr_lo <<= dots;
        self.attr_hi <<= dots;
    }

    fn quadrant(&self) -> u16 {
        ((self.v >> 4) & 4) | (self.v & 2)
    }

    /// Shift the background by the last `dots` of a tile and load the next one.
    fn shift_in_tile(&mut self, high: u8, dots: u16) {
        let load = |plane: u16, tile: u8| (plane << dots) & 0xff00 | u16::from(tile);
        self.bg_lo = load(self.bg_lo, self.pattern);
        self.bg_hi = load(self.bg_hi, high);
        self.attr_lo = load(self.attr_lo, (self.tile_attr & 1) * 255);
        self.attr_hi = load(self.attr_hi, (self.tile_attr >> 1) * 255);
        self.v = inc_x(self.v);
    }

    /// The first two tiles of the next line, dots 321 to 336.
    pub(super) fn prefetch_tiles(&mut self, count: u16) {
        if self.dot == 320 {
            self.sprites.step_secondary();
        }
        self.oam_data = self.sprites.secondary[usize::from(self.sprites.addr)];
        self.fetch_tiles(count);
        self.pass(8 * count);
    }

    /// Two more reads of the third tile's name, dots 337 to 340.
    pub(super) fn finish_line(&mut self) {
        self.fetch_addr = self.background_addr(1);
        self.tile = self.read(self.fetch_addr);
        self.sprites.addr = 0;
        self.sprites.full = false;
        self.sprites.counting = true;
        self.oam_data = self.sprites.secondary[0];
        self.pass(4);
    }
}
