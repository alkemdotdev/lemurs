//! Many whole lines between two register changes.
//!
//! While registers, sprite memory and video memory hold still, the pixels of a
//! line depend only on its number. Draw them straight from memory, then fetch
//! the last line as the chip does. Nothing older survives in its latches.
use super::{
    flags::down,
    paint::{Background, Row, SpriteSheet, copy_colors, sprite_planes, store_colors},
    still::{ALL, Columns, Shown},
};
use crate::ppu::Ppu;
use std::ops::Range;

/// The sprites on each line, one bit each. Line 240 shows none of them, but
/// the chip still fetches its sprites at the end of line 239. The last sprite
/// position reaches line 272.
pub(in crate::ppu) type SpritesByLine = [u64; 273];

/// The sprites of a line that come after the first eight.
fn after_eight(found: u64) -> u64 {
    (0..8).fold(found, |rest, _| rest & rest.wrapping_sub(1))
}

/// The sprites that each line of a band shows, out of all that reach it, if the
/// chip hides any.
#[inline(always)]
fn first_eight(found: &[u64]) -> Option<[u64; 8]> {
    let any = found.iter().fold(0, |any, line| any | line);
    if any == 0 || after_eight(any) == 0 {
        return None;
    }
    let mut shown = [0; 8];
    for (shown, &found) in shown.iter_mut().zip(found) {
        *shown = found & !after_eight(found);
    }
    (shown[..found.len()] != *found).then_some(shown)
}

/// Copy the colors in `columns` of a finished row.
#[inline(always)]
fn copy_columns(out: &mut [u8; 256], row: &[u8; 264], columns: Range<usize>) {
    if columns == (0..32) {
        // A fixed size is faster.
        copy_colors(out, &row[..256]);
    } else {
        let here = 8 * columns.start..8 * columns.end;
        copy_colors(&mut out[here.clone()], &row[here]);
    }
}

/// The same. Return the new ones among these columns.
#[inline(always)]
fn store_columns(out: &mut [u8; 256], row: &[u8; 264], columns: Range<usize>) -> Columns {
    let mut new = 0;
    if columns == (0..32) {
        // Whole rows are faster in large pieces. Eight columns share an answer.
        let out = out.as_chunks_mut::<64>().0.iter_mut();
        for (i, (out, pixels)) in out.zip(row.as_chunks::<64>().0).enumerate() {
            new |= (0xff * Columns::from(store_colors(out, pixels))) << (8 * i);
        }
    } else {
        for column in columns {
            let here = 8 * column..8 * column + 8;
            new |= Columns::from(store_colors(&mut out[here.clone()], &row[here])) << column;
        }
    }
    new
}

/// Split lines into bands that cross one row of tiles each. The scroll position
/// belongs to the first line.
fn bands(mut v: u16, mut lines: Range<u16>) -> impl Iterator<Item = (u16, Range<usize>)> {
    std::iter::from_fn(move || {
        let count = (8 - (v >> 12)).min(lines.end - lines.start);
        let first = usize::from(lines.start);
        let band = (v, first..first + usize::from(count));
        v = down(v, count);
        lines.start += count;
        (count != 0).then_some(band)
    })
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

    /// Draw lines that the video planes keep, except where they still show the
    /// right pixels.
    fn draw_lines(&mut self, lines: Range<u16>) {
        let backdrop = self.backdrop();
        let shows_background = self.mask & 8 != 0;
        let scroll = if shows_background {
            usize::from(self.fine_x)
        } else {
            0
        };
        let colors = self.background_colors();
        let background = Background::new(&self.board, self.ctrl & 16 != 0, &colors);
        // Take out what changes, so that the chip itself can be read meanwhile.
        let mut painted = std::mem::take(&mut self.painted);
        let mut video = std::mem::take(&mut self.video);
        let sheets = painted.0.sheets(self.setup(), self.cycles);
        let shown = video.shown.0.get_or_insert_with(Shown::new);
        shown.follow_sprites(&self.oam, self.sprite_height().into());
        let top = usize::from(video.first);
        let here = usize::from(lines.start) - top..usize::from(lines.end) - top;
        let mut changes = None;
        if video.tint.is_none() {
            video.emphasis[256 * here.start..256 * here.end].fill(self.mask >> 5);
        } else if video.log.0.picture != 0 {
            let rows = &mut video.log.0.rows;
            rows[here].fill(0);
            changes = Some(rows);
        }
        let mut rows: [Row; 8] = [[backdrop; 34]; 8];
        for (v, band) in bands(self.scroll_at(lines.start), lines) {
            let scene = background.scene(sheets.since, v, self.fine_x);
            let mut columns = shown.turn_to(scene, self.frame, band.clone());
            if columns == 0 {
                continue;
            }
            let found = &shown.sprites[band.clone()];
            let first_eight = first_eight(found);
            let sprites = (first_eight.as_ref()).map_or(found, |lines| &lines[..band.len()]);
            if first_eight.is_some() {
                // When a sprite enters or leaves a crowded line, another one can
                // disappear or show up anywhere. So these lines never rest.
                columns = ALL;
                shown.stale[band.clone()].fill(ALL);
            }
            // Draw everything from the first to the last of these columns.
            let columns = columns.trailing_zeros() as usize..32 - columns.leading_zeros() as usize;
            let rows = &mut rows[..band.len()];
            if shows_background {
                let tiles = columns.start..columns.end + 1;
                background.paint_lines(v, tiles, rows, &mut sheets.tiles);
            } else {
                rows.fill([backdrop; 34]);
            }
            if self.mask & 2 == 0 {
                for row in &mut *rows {
                    visible(row, scroll)[..8].copy_from_slice(&backdrop);
                }
            }
            if self.mask & 16 != 0 {
                let pixels = 8 * columns.start..8 * columns.end;
                self.cover_band(
                    band.start,
                    sprites,
                    rows,
                    scroll,
                    pixels,
                    &mut sheets.sprites,
                );
            }
            let band = band.start - top..band.end - top;
            let out = &mut video.pixels.as_chunks_mut::<256>().0[band.clone()];
            for (at, (row, out)) in band.zip(rows.iter_mut().zip(out)) {
                let row = visible(row, scroll);
                match &mut changes {
                    Some(changes) => changes[at] = store_columns(out, row, columns.clone()),
                    None => copy_columns(out, row, columns.clone()),
                }
            }
        }
        (self.video, self.painted) = (video, painted);
    }

    /// Lay sprites over the background of the lines from `line` on, as far as
    /// they reach into `pixels`. `sprites` holds those that each line shows.
    #[inline(never)]
    fn cover_band(
        &self,
        line: usize,
        sprites: &[u64],
        rows: &mut [Row],
        scroll: usize,
        pixels: Range<usize>,
        sheet: &mut SpriteSheet,
    ) {
        let halves = usize::from(self.sprite_height() / 8);
        let end = line + rows.len();
        let mut left = sprites.iter().fold(0, |any, line| any | line);
        while left != 0 {
            let index = left.trailing_zeros();
            left &= left - 1;
            let [y, name, attr, x] = self.oam.as_chunks::<4>().0[index as usize & 63];
            let (x, behind) = (usize::from(x), attr & 0x20 != 0);
            if x + 8 <= pixels.start || x >= pixels.end {
                continue;
            }
            let window = self.sprite_window(x);
            let tiles = self.sprite_tiles(name, attr);
            for (half, &(high, name)) in tiles.iter().enumerate().take(halves) {
                // The lines of this tile that fall into the band.
                let top = usize::from(y) + 1 + 8 * half;
                let (from, to) = (top.max(line), (top + 8).min(end));
                if from >= to {
                    continue;
                }
                let lines = from - line..to - line;
                let rows = rows[lines.clone()].iter_mut().zip(&sprites[lines]);
                for ((row, shown), strip) in
                    rows.zip(&sheet.tile(self, high, name, attr)[from - top..])
                {
                    if shown >> index & 1 != 0 {
                        strip.cover(visible(row, scroll), x, behind, window);
                    }
                }
            }
        }
    }

    /// The pattern table and the name of the tiles in the upper and the lower
    /// half of a sprite. A small one shows only the upper half.
    #[inline(always)]
    fn sprite_tiles(&self, name: u8, attr: u8) -> [(bool, u8); 2] {
        if self.ctrl & 0x20 == 0 {
            return [(self.ctrl & 8 != 0, name); 2];
        }
        let upper = if attr & 0x80 == 0 { 0 } else { 1 };
        [upper, upper ^ 1].map(|half| (name & 1 != 0, name & 0xfe | half))
    }

    /// Both planes of a sprite on one of its lines, leftmost pixel first.
    pub(super) fn sprite_on(&self, [y, name, attr, _]: [u8; 4], line: u16) -> [u64; 2] {
        let row = usize::from(line - 1 - u16::from(y));
        let (high, name) = self.sprite_tiles(name, attr)[row >> 3 & 1];
        let turn = if attr & 0x80 == 0 { 0 } else { 7 };
        sprite_planes(self.board.tile(high, name), row ^ turn, attr)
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
