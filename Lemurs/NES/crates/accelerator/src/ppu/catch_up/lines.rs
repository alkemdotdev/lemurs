//! Many whole lines between two register changes.
//!
//! While registers, sprite memory and video memory hold still, the pixels of a
//! line depend only on its number. Draw them straight from memory, then fetch
//! the last line as the chip does. Nothing older survives in its latches.
use super::{
    flags::down,
    paint::{Background, COLOR, Colors, KnownTiles, Row, Strip, spread},
};
use crate::ppu::Ppu;
use std::ops::Range;

/// The sprites on each line, one bit each. Line 240 shows none of them, but
/// the chip still fetches its sprites at the end of line 239. The last sprite
/// position reaches line 272.
pub(in crate::ppu) type SpritesByLine = [u64; 273];

/// What a sprite shows on any of its lines.
pub(super) struct Sprite<'a> {
    pub(super) x: usize,
    /// The pixels that the left column does not hide.
    window: u64,
    /// The first line.
    pub(super) first: u16,
    /// Turns rows upside down.
    turn: u16,
    /// The upper and the lower tile. A small sprite has the same one twice.
    tiles: [&'a [u8; 16]; 2],
    mirrored: bool,
    behind: bool,
    colors: Colors,
}

impl Sprite<'_> {
    /// Both planes of one line, leftmost pixel first.
    #[inline(always)]
    pub(super) fn planes(&self, line: u16) -> [u64; 2] {
        let row = usize::from((line - self.first) & 15 ^ self.turn);
        let tile = self.tiles[row >> 3];
        [0, 8].map(|plane| {
            let pixels = spread(tile[row & 7 | plane]);
            if self.mirrored {
                pixels.swap_bytes()
            } else {
                pixels
            }
        })
    }
}

/// The sprites of a line that come after the first eight.
fn after_eight(found: u64) -> u64 {
    (0..8).fold(found, |rest, _| rest & rest.wrapping_sub(1))
}

/// The 256 pixels in view, and eight more for a sprite that hangs over the edge.
#[inline(always)]
fn visible(row: &mut Row, scroll: usize) -> &mut [u8; 264] {
    row.as_flattened_mut()[scroll..scroll + 264]
        .as_mut_array()
        .expect("one line and eight pixels")
}

impl Ppu {
    /// Render the next `count` lines and stop on dot 340 of the last one. The
    /// beam stands on dot 340 of a line that fetched its sprites and tiles
    /// with the registers as they are now.
    #[inline(never)]
    pub(super) fn render_lines<const VIDEO: bool>(&mut self, count: u16) {
        let lines = self.scanline + 1..self.scanline + 1 + count;
        if VIDEO {
            let first = self.video.first.clamp(lines.start, lines.end);
            let end = (self.video.first + self.video.height).clamp(first, lines.end);
            if first < end {
                self.draw_lines(first..end);
            }
        }
        // The beam evaluates sprites on the last line by itself.
        let overflow = self.first_overflow(lines.start..lines.end - 1);
        let collision = self.first_collision(lines.clone());
        self.status |= if overflow.is_some() { 0x20 } else { 0 };
        self.status |= if collision.is_some() { 0x40 } else { 0 };
        self.cross_lines(lines);
    }

    /// Find the sprites on some lines and on the one after them. Mark where
    /// each sprite begins and ends, then carry the marks down the picture.
    pub(in crate::ppu) fn sprites_by_line(&self, lines: Range<u16>) -> SpritesByLine {
        let mut marks = [0; 273];
        let first = usize::from(lines.start);
        let height = usize::from(self.sprite_height());
        for (i, [y, ..]) in self.oam.as_chunks::<4>().0.iter().enumerate() {
            let top = usize::from(*y) + 1;
            marks[top.max(first)] ^= 1 << i;
            marks[(top + height).max(first)] ^= 1 << i;
        }
        let mut shown = 0;
        for line in &mut marks[first..=usize::from(lines.end)] {
            shown ^= *line;
            *line = shown;
        }
        marks
    }

    /// Draw lines that the video planes keep.
    fn draw_lines(&mut self, lines: Range<u16>) {
        let sprites = self.sprites_by_line(lines.clone());
        let backdrop = self.backdrop();
        let shows_background = self.mask & 8 != 0;
        let scroll = if shows_background {
            usize::from(self.fine_x)
        } else {
            0
        };
        let colors = self.background_colors();
        let background = Background::new(&self.board, self.ctrl & 16 != 0, &colors);
        let mut known = KnownTiles::new();

        let planes = usize::from(lines.start - self.video.first) * 256;
        let planes = planes..planes + 256 * lines.len();
        self.video.emphasis[planes.clone()].fill(self.mask >> 5);
        // Lines that cross the same row of tiles form a band.
        let mut band: [Row; 8] = [[backdrop; 34]; 8];
        let mut v = self.scroll_at(lines.start);
        let mut line = lines.start;
        while line < lines.end {
            let fine = usize::from(v >> 12);
            let rows = (8 - fine).min(usize::from(lines.end - line));
            if shows_background {
                background.paint_lines(v, fine..fine + rows, &mut band, &mut known);
            } else {
                band = [[backdrop; 34]; 8];
            }
            let band = &mut band[fine..fine + rows];
            if self.mask & 2 == 0 {
                for row in &mut *band {
                    visible(row, scroll)[..8].copy_from_slice(&backdrop);
                }
            }
            if self.mask & 16 != 0 {
                let found = &sprites[usize::from(line)..usize::from(line) + rows];
                self.cover_band(line, found, band, scroll);
            }
            let start = usize::from(line - self.video.first) * 256;
            let out = self.video.pixels[start..start + 256 * rows].as_chunks_mut::<256>();
            for (out, row) in out.0.iter_mut().zip(band) {
                for (out, pixel) in out.iter_mut().zip(visible(row, scroll)) {
                    *out = *pixel & COLOR;
                }
            }
            v = down(v, rows as u16);
            line += rows as u16;
        }
    }

    /// Lay sprites over the background of neighboring lines. `found` holds those
    /// in reach of each line. The chip shows the first eight.
    fn cover_band(&self, line: u16, found: &[u64], band: &mut [Row], scroll: usize) {
        let mut sprites = found.iter().fold(0, |any, line| any | line);
        let mut hidden = [0; 8];
        if after_eight(sprites) != 0 {
            for (hidden, &found) in hidden.iter_mut().zip(found) {
                *hidden = after_eight(found);
            }
        }
        let height = self.sprite_height();
        let end = line + band.len() as u16;
        while sprites != 0 {
            let index = sprites.trailing_zeros();
            sprites &= sprites - 1;
            let sprite = self.sprite(index as usize);
            let from = sprite.first.max(line);
            let to = (sprite.first + height).min(end);
            let rows = usize::from(from - line)..usize::from(to - line);
            let shown = hidden[rows.clone()]
                .iter()
                .map(|hidden| hidden >> index & 1 == 0);
            for ((line, row), shown) in (from..).zip(&mut band[rows]).zip(shown) {
                if shown {
                    let [lo, hi] = sprite.planes(line);
                    let strip = Strip {
                        lo,
                        hi,
                        behind: sprite.behind,
                        colors: sprite.colors,
                    };
                    strip.cover(visible(row, scroll), sprite.x, sprite.window);
                }
            }
        }
    }

    /// A sprite as the control and mask registers show it now.
    #[inline(always)]
    pub(super) fn sprite(&self, index: usize) -> Sprite<'_> {
        let [y, tile, attr, x] = self.oam.as_chunks::<4>().0[index & 63];
        let (high, upper, lower) = if self.ctrl & 0x20 == 0 {
            (self.ctrl & 8 != 0, tile, tile)
        } else {
            (tile & 1 != 0, tile & 0xfe, tile | 1)
        };
        Sprite {
            x: x.into(),
            window: self.sprite_window(x.into()),
            first: u16::from(y) + 1,
            turn: if attr & 0x80 == 0 { 0 } else { 15 },
            tiles: [upper, lower].map(|name| self.board.tile(high, name)),
            mirrored: attr & 0x40 != 0,
            behind: attr & 0x20 != 0,
            colors: self.sprite_colors(4 | attr & 3),
        }
    }

    /// Move to the end of the last of `lines`. Its evaluation and fetches
    /// replace everything that earlier lines left in the chip.
    fn cross_lines(&mut self, lines: Range<u16>) {
        let last = lines.end - 1;
        if self.board.clocks_irq() {
            self.clock_lines(lines.start..last);
        }
        self.cycles += 341 * u64::from(last - lines.start) + 1;
        self.scanline = last;
        self.dot = 0;
        // The first dot idles on the background's pattern table.
        self.board
            .observe(u16::from(self.ctrl & 16) << 8, self.cycles);
        self.evaluate_until(256);
        self.v = down(self.v, lines.len() as u16);
        self.pass(256);
        debug_assert!(self.sprites.in_step(256));
        self.fetch_units(8);
        self.pass(64);
        self.prefetch_tiles(2);
        self.finish_line();
    }

    /// Show an MMC3 every address of whole lines.
    fn clock_lines(&mut self, lines: Range<u16>) {
        // Evaluation on a line finds the sprites that the next one shows. Only
        // tall sprites choose their own pattern table.
        let tall = self.ctrl & 0x20 != 0;
        let sprites = tall.then(|| self.sprites_by_line(lines.clone()));
        let mut cycle = self.cycles + 1;
        for line in lines {
            let next = usize::from(line) + 1;
            let found = sprites.as_ref().map_or(0, |by_line| by_line[next]);
            let tables = self.pattern_tables(self.tables_of(found));
            self.board.present_line(tables, cycle);
            cycle += 341;
        }
    }

    /// The pattern table that each unit reads after evaluation finds these
    /// sprites.
    pub(in crate::ppu) fn tables_of(&self, mut sprites: u64) -> u8 {
        if self.ctrl & 0x20 == 0 {
            return if self.ctrl & 8 == 0 { 0 } else { 0xff };
        }
        // An empty slot holds tile $ff, which selects the high table.
        let mut units = 0xff;
        for unit in 0..8 {
            if sprites == 0 {
                break;
            }
            let tile = self.oam[sprites.trailing_zeros() as usize * 4 + 1];
            units &= !(u8::from(tile & 1 == 0) << unit);
            sprites &= sprites - 1;
        }
        units
    }
}
